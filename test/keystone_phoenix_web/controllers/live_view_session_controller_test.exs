defmodule KeystonePhoenixWeb.LiveViewSessionControllerTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  import Plug.Conn

  alias KeystonePhoenixWeb.LiveViewSessionController

  test "stores the refresh token in an encrypted session cookie", %{conn: conn} do
    conn = store_browser_session(conn, "refresh-token")

    assert json_response(conn, 200)["data"] == %{"stored" => true}
    assert get_session(conn, LiveViewSessionController.session_key()) == "refresh-token"
    [cookie] = get_resp_header(conn, "set-cookie")
    assert cookie =~ "_keystone_phoenix_key="
    assert cookie =~ "HttpOnly"
    assert cookie =~ "SameSite=Lax"
    assert String.downcase(cookie) =~ "max-age=1209600"
  end

  test "rejects values that were not issued for the browser session", %{conn: conn} do
    for credential <- ["", "unverified-refresh-token"] do
      response = post(conn, "/auth/liveview-session", %{"refreshToken" => credential})

      assert json_response(response, 422)["error"]["code"] == "validation_failed"
      refute get_session(response, LiveViewSessionController.session_key())
    end
  end

  test "clears only the refresh token so another login can persist on the same page" do
    conn = get(build_conn(), "/login")
    [_, csrf_token] = Regex.run(~r/name="csrf-token" content="([^"]+)"/, response(conn, 200))

    conn =
      conn
      |> browser_request(csrf_token)
      |> store_browser_session("previous-refresh")

    assert json_response(conn, 200)["data"]["stored"]

    conn = conn |> browser_request(csrf_token) |> delete("/auth/liveview-session")

    assert json_response(conn, 200)["data"] == %{"cleared" => true}
    assert get_session(conn, LiveViewSessionController.session_key()) == nil

    # 浏览器未重新加载页面，下一次登录仍提交原页面的 CSRF 令牌。
    conn =
      conn
      |> browser_request(csrf_token)
      |> store_browser_session("replacement-refresh")

    assert json_response(conn, 200)["data"]["stored"]
  end

  # 使用 LiveView 登录事件同样生成的凭据，验证 HTTP 入口的 Cookie 行为。
  defp store_browser_session(conn, token) do
    credential = LiveViewSessionController.cookie_exchange(@endpoint, token)
    post(conn, "/auth/liveview-session", %{"refreshToken" => credential})
  end

  defp browser_request(conn, csrf_token) do
    conn
    |> recycle()
    |> put_private(:plug_skip_csrf_protection, false)
    |> put_req_header("x-csrf-token", csrf_token)
  end
end
