defmodule KeystonePhoenixWeb.Plugs.RequireHostTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias KeystonePhoenixWeb.Plugs.RequireHost

  setup do
    previous = Application.get_env(:keystone_phoenix, :allowed_hosts)

    on_exit(fn -> Application.put_env(:keystone_phoenix, :allowed_hosts, previous) end)
    :ok
  end

  test "allows configured host names case insensitively" do
    Application.put_env(:keystone_phoenix, :allowed_hosts, ["dash.likanug.top"])

    conn = conn(:get, "/") |> Map.put(:host, "DASH.LIKANUG.TOP")

    refute RequireHost.call(conn, []).halted
  end

  test "rejects the Fly default hostname when a production host is configured" do
    Application.put_env(:keystone_phoenix, :allowed_hosts, ["dash.likanug.top"])

    conn = RequireHost.call(conn(:get, "/"), [])

    assert conn.halted
    assert conn.status == 404
    assert conn.resp_body == ""
    assert get_resp_header(conn, "cache-control") == ["no-store"]
  end

  test "allows local requests when no host allowlist is configured" do
    Application.put_env(:keystone_phoenix, :allowed_hosts, [])

    refute RequireHost.call(conn(:get, "/"), []).halted
  end
end
