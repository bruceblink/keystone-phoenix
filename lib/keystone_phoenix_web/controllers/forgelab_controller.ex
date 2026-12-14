defmodule KeystonePhoenixWeb.ForgeLabController do
  use KeystonePhoenixWeb, :controller

  plug KeystonePhoenixWeb.Plugs.RejectApiKey
  plug KeystonePhoenixWeb.Plugs.Authenticate

  alias KeystonePhoenix.ForgeLab.Access
  alias KeystonePhoenixWeb.ApiResponse

  @doc "返回 ForgeLab 使用的当前用户身份和服务端计算能力。"
  def access(conn, _params) do
    case Access.for_user(conn.assigns.current_user) do
      {:ok, access} ->
        json(conn, ApiResponse.ok(access))

      {:error, :authorization_unavailable} ->
        conn
        |> put_status(:service_unavailable)
        |> json(ApiResponse.error(:authorization_unavailable, "授权服务暂不可用"))

      {:error, :permission_denied} ->
        conn
        |> put_status(:forbidden)
        |> json(ApiResponse.error(:permission_denied, "该接口不支持 API Key"))
    end
  end
end
