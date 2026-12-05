defmodule KeystonePhoenixWeb.LiveViewSessionController do
  use KeystonePhoenixWeb, :controller

  alias KeystonePhoenixWeb.ApiResponse

  @session_key "liveview_refresh_token"
  @cookie_exchange_salt "liveview cookie exchange"

  @doc "为已完成登录的 LiveView 生成 5 分钟内可写入浏览器 Cookie 的凭据。"
  def cookie_exchange(socket, refresh_token) do
    Phoenix.Token.encrypt(socket, @cookie_exchange_salt, refresh_token, max_age: 300)
  end

  @doc "核验 LiveView 下发的凭据，再把刷新令牌写入加密 Cookie。"
  def store(conn, %{"refreshToken" => credential}) when is_binary(credential) do
    case Phoenix.Token.decrypt(conn, @cookie_exchange_salt, credential) do
      {:ok, token} ->
        conn
        |> put_session(@session_key, token)
        |> json(ApiResponse.ok(%{"stored" => true}))

      {:error, _reason} ->
        invalid_cookie_exchange(conn)
    end
  end

  def store(conn, _params), do: invalid_cookie_exchange(conn)

  defp invalid_cookie_exchange(conn) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(ApiResponse.error(:validation_failed, "refreshToken 无效"))
  end

  @doc "删除 Cookie 中的 LiveView 刷新令牌。"
  def clear(conn, _params) do
    # 保留当前页面的 CSRF 状态，退出后在同一页面登录仍可保存新会话。
    conn
    |> delete_session(@session_key)
    |> json(ApiResponse.ok(%{"cleared" => true}))
  end

  @doc "Returns the refresh token key used by the encrypted session cookie."
  def session_key, do: @session_key
end
