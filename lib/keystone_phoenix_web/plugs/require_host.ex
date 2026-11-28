defmodule KeystonePhoenixWeb.Plugs.RequireHost do
  @moduledoc "限制生产入口只能使用配置的公开主机名。"

  import Plug.Conn

  @doc "返回 Plug 初始化参数。"
  def init(opts), do: opts

  @doc "拒绝未登记的 Host，避免通过 Fly 默认域名或内部地址绕过正式域名入口。"
  def call(conn, _opts) do
    allowed_hosts = Application.get_env(:keystone_phoenix, :allowed_hosts, [])

    if allowed_hosts == [] or String.downcase(conn.host) in allowed_hosts do
      conn
    else
      conn
      |> put_resp_header("cache-control", "no-store")
      |> send_resp(404, "")
      |> halt()
    end
  end
end
