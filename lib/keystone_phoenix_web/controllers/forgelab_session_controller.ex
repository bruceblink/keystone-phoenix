defmodule KeystonePhoenixWeb.ForgeLabSessionController do
  use KeystonePhoenixWeb, :controller

  alias KeystonePhoenix.Auth
  alias KeystonePhoenix.ForgeLab.Access

  @session_key "liveview_refresh_token"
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
    refresh_token = get_session(conn, @session_key)
    Auth.logout(refresh_token)

    {:ok, configure_session(conn, drop: true),
     %{
       "type" => @message_type,
       "authenticated" => false,
       "status" => "logged_out",
       "targetOrigin" => target_origin
     }}
  end

  defp session_message(conn, _action, target_origin) do
    case get_session(conn, @session_key) do
      refresh_token when is_binary(refresh_token) and refresh_token != "" ->
        refreshed_message(conn, refresh_token, target_origin)

      _ ->
        {:ok, conn,
         %{
           "type" => @message_type,
           "authenticated" => false,
           "status" => "signed_out",
           "targetOrigin" => target_origin
         }}
    end
  end

  defp refreshed_message(conn, refresh_token, target_origin) do
    with {:ok, tokens} <- Auth.refresh(refresh_token),
         {:ok, user} <- Auth.authenticate_access_token(tokens.token) do
      {:ok, put_session(conn, @session_key, tokens.refresh_token),
       %{
         "type" => @message_type,
         "authenticated" => true,
         "status" => "authenticated",
         "targetOrigin" => target_origin,
         "accessToken" => tokens.token,
         "access" => Access.for_user(user)
       }}
    else
      _ ->
        {:ok, conn,
         %{
           "type" => @message_type,
           "authenticated" => false,
           "status" => "signed_out",
           "targetOrigin" => target_origin
         }}
    end
  end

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
