defmodule KeystonePhoenixWeb.ForgeLabController do
  use KeystonePhoenixWeb, :controller

  plug KeystonePhoenixWeb.Plugs.RejectApiKey
  plug KeystonePhoenixWeb.Plugs.Authenticate

  alias KeystonePhoenix.ForgeLab.Access
  alias KeystonePhoenixWeb.ApiResponse

  @doc "返回 ForgeLab 使用的当前用户身份和服务端计算能力。"
  def access(conn, _params) do
    json(conn, ApiResponse.ok(Access.for_user(conn.assigns.current_user)))
  end
end
