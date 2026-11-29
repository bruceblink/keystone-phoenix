defmodule KeystonePhoenixWeb.LiveViewSessionControllerTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  import Plug.Conn

  test "stores the refresh token in an encrypted session cookie", %{conn: conn} do
    conn = post(conn, "/auth/liveview-session", %{"refreshToken" => "refresh-token"})

    assert json_response(conn, 200)["data"] == %{"stored" => true}
    [cookie] = get_resp_header(conn, "set-cookie")
    assert cookie =~ "_keystone_phoenix_key="
    assert cookie =~ "HttpOnly"
    assert cookie =~ "SameSite=Lax"
    assert String.downcase(cookie) =~ "max-age=1209600"
  end

  test "rejects an empty refresh token", %{conn: conn} do
    conn = post(conn, "/auth/liveview-session", %{"refreshToken" => ""})

    assert json_response(conn, 422)["error"]["code"] == "validation_failed"
  end

  test "clears the refresh token from the session cookie", %{conn: conn} do
    conn = post(conn, "/auth/liveview-session", %{"refreshToken" => "refresh-token"})
    conn = recycle(conn) |> delete("/auth/liveview-session")

    assert json_response(conn, 200)["data"] == %{"cleared" => true}
    [cookie] = get_resp_header(conn, "set-cookie")
    assert cookie =~ "_keystone_phoenix_key="
    assert String.downcase(cookie) =~ "max-age=0"
  end
end
