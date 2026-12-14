defmodule KeystonePhoenixWeb.ForgeLabSessionController do
  use KeystonePhoenixWeb, :controller

  alias KeystonePhoenix.Auth.SessionRevocation
  alias KeystonePhoenix.Auth.BrowserSession
  alias KeystonePhoenix.ForgeLab.Access
  alias KeystonePhoenixWeb.ForgeLabOrigin
  alias KeystonePhoenixWeb.LiveViewSessionController

  @message_type "keystone-forgelab-session"

  @doc "通过受控跨窗口消息把当前 Keystone 会话交给 ForgeLab。"
  def show(conn, params) do
    origin = params["target_origin"]

    cond do
      not ForgeLabOrigin.allowed?(origin) ->
        conn |> no_store() |> send_resp(:bad_request, "invalid target origin")

      params["action"] == "logout" ->
        # Retain a limited compatibility window for deployed GET clients.
        # Referer must be a real browser source, not merely a query parameter.
        if ForgeLabOrigin.legacy_matches?(conn, origin) do
          {conn, message, _status} = logout_message(conn, origin)
          render_bridge(conn, origin, message)
        else
          conn |> no_store() |> send_resp(:forbidden, "invalid logout source")
        end

      true ->
        {:ok, conn, message} = session_message(conn, params["action"], origin)
        render_bridge(conn, origin, message)
    end
  end

  @doc "Credentialed POST logout; never accepts a caller-supplied origin in place of Origin."
  def logout(conn, _params) do
    origin = conn.body_params["target_origin"]

    if json_request?(conn) and ForgeLabOrigin.request_matches?(conn, origin) do
      {conn, message, status} = logout_message(conn, origin)
      conn |> no_store() |> put_status(status) |> json(message)
    else
      conn |> no_store() |> send_resp(:forbidden, "invalid logout source")
    end
  end

  defp json_request?(conn) do
    case get_req_header(conn, "content-type") do
      [content_type] ->
        match?({:ok, "application", "json", _}, Plug.Conn.Utils.media_type(content_type))

      _ ->
        false
    end
  end

  defp logout_message(conn, origin) do
    key = LiveViewSessionController.session_key()

    case SessionRevocation.browser_logout(get_session(conn, key)) do
      {:ok, _outcome} ->
        {delete_session(conn, key), unauthenticated_message(origin, "logged_out"), :ok}

      {:error, :unavailable} ->
        {conn, failure_message(origin, "unavailable", "service_unavailable"),
         :service_unavailable}
    end
  end

  defp session_message(conn, _action, target_origin) do
    case get_session(conn, LiveViewSessionController.session_key()) do
      refresh_token when is_binary(refresh_token) and refresh_token != "" ->
        refreshed_message(conn, refresh_token, target_origin)

      _ ->
        {:ok, conn, unauthenticated_message(target_origin, "signed_out")}
    end
  end

  defp refreshed_message(conn, refresh_token, target_origin) do
    # ForgeLab 与管理台共用浏览器会话，回调只签发短期访问令牌。
    with {:ok, %{user: user, token: token}} <- BrowserSession.restore(refresh_token),
         {:ok, access} <- Access.for_user(user) do
      {:ok, conn,
       %{
         "type" => @message_type,
         "authenticated" => true,
         "status" => "authenticated",
         "targetOrigin" => target_origin,
         "accessToken" => token,
         "access" => access
       }}
    else
      {:error, :invalid_refresh_token} ->
        {:ok, conn, unauthenticated_message(target_origin, "signed_out")}

      {:error, :authorization_unavailable} ->
        {:ok, conn, failure_message(target_origin, "unavailable", "authorization_unavailable")}

      {:error, :permission_denied} ->
        {:ok, conn, failure_message(target_origin, "denied", "permission_denied")}

      {:error, :unavailable} ->
        {:ok, conn, failure_message(target_origin, "unavailable", "service_unavailable")}
    end
  end

  defp unauthenticated_message(target_origin, status) do
    %{
      "type" => @message_type,
      "authenticated" => false,
      "status" => status,
      "targetOrigin" => target_origin
    }
  end

  defp failure_message(target_origin, status, code),
    do: Map.put(unauthenticated_message(target_origin, status), "errorCode", code)

  defp render_bridge(conn, target_origin, message) do
    payload = Jason.encode!(message)

    html = """
    <!doctype html>
    <meta charset="utf-8">
    <title>ForgeLab session bridge</title>
    <script>
      (() => {
        const targetOrigin = #{Jason.encode!(target_origin)};
        const message = #{payload};
        const receiver = window.opener || window.parent;
        if (receiver && receiver !== window) {
          receiver.postMessage(message, targetOrigin);
        }
        if (window.opener) window.close();
      })();
    </script>
    """

    conn
    |> delete_resp_header("x-frame-options")
    |> no_store()
    |> put_resp_header("cross-origin-opener-policy", "unsafe-none")
    |> put_resp_header(
      "content-security-policy",
      "default-src 'none'; base-uri 'none'; frame-ancestors #{target_origin}; " <>
        "script-src 'unsafe-inline'"
    )
    |> put_resp_content_type("text/html")
    |> send_resp(:ok, html)
  end

  defp no_store(conn) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("pragma", "no-cache")
    |> put_resp_header("expires", "0")
  end
end
