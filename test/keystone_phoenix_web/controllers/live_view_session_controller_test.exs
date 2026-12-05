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

  test "clears only the refresh token so another login can persist on the same page" do
    conn = get(build_conn(), "/login")
    [_, csrf_token] = Regex.run(~r/name="csrf-token" content="([^"]+)"/, response(conn, 200))

    conn =
      conn
      |> browser_request(csrf_token)
      |> post("/auth/liveview-session", %{"refreshToken" => "previous-refresh"})

    assert json_response(conn, 200)["data"]["stored"]

    conn = conn |> browser_request(csrf_token) |> delete("/auth/liveview-session")

    assert json_response(conn, 200)["data"] == %{"cleared" => true}
    assert get_session(conn, KeystonePhoenixWeb.LiveViewSessionController.session_key()) == nil

    # 浏览器未重新加载页面，下一次登录仍提交原页面的 CSRF 令牌。
    conn =
      conn
      |> browser_request(csrf_token)
      |> post("/auth/liveview-session", %{"refreshToken" => "replacement-refresh"})

    assert json_response(conn, 200)["data"]["stored"]
  end

  defp browser_request(conn, csrf_token) do
    conn
    |> recycle()
    |> put_private(:plug_skip_csrf_protection, false)
    |> put_req_header("x-csrf-token", csrf_token)
  end
end
