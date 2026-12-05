defmodule KeystonePhoenixWeb.LiveViewSessionRestoreTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  import Ecto.Query
  import Phoenix.LiveViewTest
  import KeystonePhoenixWeb.LiveAuthenticationTestSupport

  alias KeystonePhoenix.Auth
  alias KeystonePhoenix.Log.SysLoginInfo
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.User.SysUser

  setup do
    ensure_captcha_config()
    disable_captcha()

    username = "refresh_admin_#{System.unique_integer([:positive])}"
    admin_role = Repo.get_by!(SysRole, role_key: "admin", deleted: false)

    {:ok, user} =
      %SysUser{}
      |> SysUser.create_changeset(%{
        "username" => username,
        "nickname" => "Refresh 管理员",
        "password" => "Strong!123",
        "role_id" => admin_role.role_id,
        "status" => 1
      })
      |> Repo.insert()

    {:ok, user: user}
  end

  test "restores repeated page loads from the same cookie", %{conn: conn, user: user} do
    {:ok, login, _html} = live(conn, "/login")
    render_submit(login, "login", login_params(user))

    cookie = save_login_cookie(login)
    path = "/users?users_username=#{user.username}"
    static_conn = cookie |> browser_conn() |> get(path)
    html = html_response(static_conn, 200)
    assert html =~ "正在恢复登录状态"
    refute html =~ ~s(id="login-form")

    {:ok, first, _html} = live(static_conn)
    {:ok, second, _html} = live(browser_conn(cookie), path)

    for view <- [first, second] do
      assert has_element?(view, "#live-view-auth-hook[phx-hook='LiveViewAuth']")
      assert has_element?(view, "#users-table-title")
      assigns = live_socket(view).assigns
      assert assigns.current_user["username"] == user.username
      assert assigns.user_query == user.username
      assert {:ok, %{user_id: user_id}} = Auth.authenticate_access_token(assigns.access_token)
      assert user_id == user.user_id
      refute_push_event(view, "persist-liveview-session", %{"refreshToken" => _})
    end

    # 页面刷新不会再次写登录成功审计。
    logins = from(log in SysLoginInfo, where: log.username == ^user.username and log.status == 1)
    assert Repo.aggregate(logins, :count) == 1
  end

  test "saving a takeover session allows reload and leaves the old cookie revoked", %{
    conn: conn,
    user: user
  } do
    {:ok, first, _html} = live(conn, "/login")
    render_submit(first, "login", login_params(user))
    old_cookie = save_login_cookie(first)

    {:ok, second, _html} = live(build_conn(), "/login")
    render_submit(second, "login", login_params(user))
    render_click(element(second, "button[phx-click='force-login']"))
    new_cookie = save_login_cookie(second)

    {:ok, old_view, _html} = live(browser_conn(old_cookie), "/monitor")
    assert has_element?(old_view, "#login-form")
    refute_push_event(old_view, "clear-liveview-session", %{})

    {:ok, new_view, _html} = live(browser_conn(new_cookie), "/monitor")
    assert has_element?(new_view, ".monitor-page")

    render_click(element(new_view, "button[phx-click='logout']"))
    assert_push_event(new_view, "clear-liveview-session", %{})
    assert has_element?(new_view, "#login-form")

    {:ok, after_logout, _html} = live(browser_conn(new_cookie), "/monitor")
    assert has_element?(after_logout, "#login-form")
  end

  test "a stale browser cookie cannot restore or revoke an API-rotated session", %{
    conn: conn,
    user: user
  } do
    {:ok, login, _html} = live(conn, "/login")
    render_submit(login, "login", login_params(user))
    cookie = save_login_cookie(login)
    token = live_socket(login).assigns.refresh_token
    assert {:ok, rotated} = Auth.refresh(token)

    {:ok, view, _html} = live(browser_conn(cookie), "/monitor")
    assert has_element?(view, "#login-form")
    assert {:ok, _user} = Auth.authenticate_access_token(rotated.token)
  end

  test "the login event asks the browser to save the cookie before opening the ForgeLab callback",
       %{conn: conn, user: user} do
    origin = "https://lab.likanug.top"
    previous = Application.get_env(:keystone_phoenix, :cors_allowed_origins)
    Application.put_env(:keystone_phoenix, :cors_allowed_origins, [origin])
    on_exit(fn -> Application.put_env(:keystone_phoenix, :cors_allowed_origins, previous) end)

    {:ok, view, _html} = live(conn, "/login?" <> URI.encode_query(%{"forgelab_origin" => origin}))
    render_submit(view, "login", login_params(user))

    path = "/forgelab/session?" <> URI.encode_query(%{"target_origin" => origin})

    assert_push_event(view, "persist-liveview-session", %{
      "refreshToken" => credential,
      "returnTo" => ^path
    })

    cookie = store_and_read_cookie(credential)

    assert browser_conn(cookie) |> get(path) |> html_response(200) =~ ~s("authenticated":true)
  end

  test "anonymous mount does not clear the browser cookie", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/login")

    # 空会话无需发起清理请求，避免覆盖同一页面随后保存的登录状态。
    refute_push_event(view, "clear-liveview-session", %{})
  end

  # 使用 LiveView 实际发出的凭据换取 HTTP Cookie。
  defp save_login_cookie(view) do
    assert_push_event(view, "persist-liveview-session", %{"refreshToken" => credential})
    refute credential == live_socket(view).assigns.refresh_token
    store_and_read_cookie(credential)
  end

  defp store_and_read_cookie(credential) do
    conn = post(build_conn(), "/auth/liveview-session", %{"refreshToken" => credential})
    assert json_response(conn, 200)["data"]["stored"]
    [set_cookie] = get_resp_header(conn, "set-cookie")
    set_cookie |> String.split(";", parts: 2) |> hd()
  end

  defp browser_conn(cookie), do: put_req_header(build_conn(), "cookie", cookie)
end
