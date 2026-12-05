defmodule KeystonePhoenixWeb.LiveViewSessionRestoreTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import KeystonePhoenixWeb.LiveAuthenticationTestSupport, only: [live_socket: 1]

  alias KeystonePhoenix.Auth
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.User.SysUser

  setup do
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

    {:ok, tokens} = Auth.login_plaintext(user.username, "Strong!123")

    on_exit(fn -> Auth.logout(tokens.refresh_token) end)
    {:ok, tokens: tokens, username: username}
  end

  test "restores the LiveView session after a browser refresh", %{
    conn: conn,
    tokens: tokens,
    username: username
  } do
    conn = post(conn, "/auth/liveview-session", %{"refreshToken" => tokens.refresh_token})
    [set_cookie] = get_resp_header(conn, "set-cookie")
    cookie = set_cookie |> String.split(";", parts: 2) |> hd()

    conn = build_conn() |> put_req_header("cookie", cookie)
    {:ok, view, _html} = live(conn, "/")

    assert has_element?(view, "#live-view-auth-hook[phx-hook='LiveViewAuth']")
    assert live_socket(view).assigns.current_user["username"] == username
    assert has_element?(view, ".sidebar-version", "Phoenix")
  end

  test "anonymous mount does not clear the browser cookie", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/login")

    # 空会话无需发起清理请求，避免覆盖同一页面随后保存的登录状态。
    refute_push_event(view, "clear-liveview-session", %{})
  end
end
