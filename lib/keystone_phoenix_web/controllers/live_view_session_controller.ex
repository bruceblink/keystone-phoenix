defmodule KeystonePhoenixWeb.LiveViewSessionController do
  use KeystonePhoenixWeb, :controller

  alias KeystonePhoenixWeb.ApiResponse

  @session_key "liveview_refresh_token"

  @doc "Stores the current LiveView refresh token in the encrypted browser session cookie."
  def store(conn, %{"refreshToken" => token}) when is_binary(token) and token != "" do
    conn
    |> put_session(@session_key, token)
    |> json(ApiResponse.ok(%{"stored" => true}))
  end

  def store(conn, _params) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(ApiResponse.error(:validation_failed, "refreshToken 无效"))
  end

  @doc "Removes the LiveView refresh token from the browser session cookie."
  def clear(conn, _params) do
    # 保留当前页面的 CSRF 状态，退出后在同一页面登录仍可保存新会话。
    conn
    |> delete_session(@session_key)
    |> json(ApiResponse.ok(%{"cleared" => true}))
  end

  @doc "Returns the refresh token key used by the encrypted session cookie."
  def session_key, do: @session_key
end
