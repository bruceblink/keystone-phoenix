defmodule KeystonePhoenixWeb.ForgeLabSessionController do
  use KeystonePhoenixWeb, :controller

  alias KeystonePhoenix.Auth.SessionRevocation
  alias KeystonePhoenix.Auth.BrowserSession
  alias KeystonePhoenix.ForgeLab.Access
  alias KeystonePhoenixWeb.LiveViewSessionController

  @message_type "keystone-forgelab-session"

  @doc "通过受控跨窗口消息把当前 Keystone 会话交给 ForgeLab。"
  def show(conn, params) do
    with {:ok, target_origin} <- target_origin(params["target_origin"]),
         {:ok, conn, message} <- session_message(conn, params["action"], target_origin) do
      render_bridge(conn, target_origin, message)
    else
      {:error, :invalid_origin} ->
        send_resp(conn, :bad_request, "invalid target origin")
    end
  end

  defp session_message(conn, "logout", target_origin) do
    key = LiveViewSessionController.session_key()

    case SessionRevocation.browser_logout(get_session(conn, key)) do
      {:ok, _outcome} ->
        # 只在撤销已提交或确认没有对应会话后清除 Cookie，保留 CSRF 状态。
        {:ok, delete_session(conn, key), unauthenticated_message(target_origin, "logged_out")}

      {:error, :unavailable} ->
        {:ok, conn, failure_message(target_origin, "unavailable", "service_unavailable")}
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
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("pragma", "no-cache")
    |> put_resp_header("expires", "0")
    |> put_resp_header("cross-origin-opener-policy", "unsafe-none")
    |> put_resp_header(
      "content-security-policy",
      "default-src 'none'; base-uri 'none'; frame-ancestors #{target_origin}; " <>
        "script-src 'unsafe-inline'"
    )
    |> put_resp_content_type("text/html")
    |> send_resp(:ok, html)
  end

  defp target_origin(origin) do
    allowed_origins = Application.get_env(:keystone_phoenix, :cors_allowed_origins, [])

    if is_binary(origin) and origin in allowed_origins and valid_origin?(origin),
      do: {:ok, origin},
      else: {:error, :invalid_origin}
  end

  defp valid_origin?(origin) do
    uri = URI.parse(origin)
    uri.scheme == "https" and is_binary(uri.host) and uri.path in [nil, ""] and uri.query == nil
  end
end
