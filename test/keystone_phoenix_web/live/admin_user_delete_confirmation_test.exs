defmodule KeystonePhoenixWeb.AdminUserDeleteConfirmationTest do
  @moduledoc "用真实 LiveView 和事务数据库验收用户批量删除确认。"

  use KeystonePhoenixWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import KeystonePhoenixWeb.LiveAuthenticationTestSupport

  alias KeystonePhoenix.Auth
  alias KeystonePhoenix.Auth.{AuthSession, Mfa, Token}
  alias KeystonePhoenix.Auth.Mfa.Totp
  alias KeystonePhoenix.Authz.{PolicyCache, SysPermission, SysRolePermission}
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.User.{RoleMembership, SysUser}

  setup do
    ensure_captcha_config()
    disable_captcha()
    clear_config_cache()
    on_exit(&clear_config_cache/0)

    role = create_role(["user:read", "user:delete"])
    {:ok, admin} = create_user(%{"role_id" => role.role_id})
    {:ok, admin: admin}
  end

  @tag :integration
  test "取消关闭确认框但保留选择和用户", %{conn: conn, admin: admin} do
    {:ok, selected} = create_user(%{})
    {:ok, view, _html} = login_view(conn, admin)
    select_users(view, [selected])

    assert has_element?(view, "#user-delete-modal[data-open='true']")
    assert has_element?(view, "#user-delete-modal[aria-labelledby='user-delete-modal-title']")
    assert has_element?(view, "#user-delete-modal button[autofocus]", "取消")
    assert has_element?(view, "form#user-delete-cancel-form[method='dialog']")
    assert has_element?(view, "button[form='user-delete-cancel-form'][type='submit']")

    assert has_element?(
             view,
             "#user-delete-form input[name='user-ids'][value='#{selected.user_id}']"
           )

    render_click(view, "close-user-delete")

    assert live_socket(view).assigns.active_modal == nil
    assert live_socket(view).assigns.selected_user_ids == [to_string(selected.user_id)]
    refute Repo.get!(SysUser, selected.user_id).deleted
  end

  @tag :integration
  test "提交确认只删除选中用户", %{conn: conn, admin: admin} do
    {:ok, selected} = create_user(%{})
    {:ok, retained} = create_user(%{})
    {:ok, view, _html} = login_view(conn, admin)
    select_users(view, [selected])

    view
    |> form("#user-delete-form")
    |> render_submit()

    assert render(view) =~ "已删除 1 个用户"
    assert live_socket(view).assigns.active_modal == nil
    assert live_socket(view).assigns.selected_user_ids == []
    assert Repo.get!(SysUser, selected.user_id).deleted
    refute Repo.get!(SysUser, retained.user_id).deleted
  end

  @tag :integration
  test "删除失败时保留确认框、选择和错误反馈", %{conn: conn, admin: admin} do
    {:ok, unrelated} = create_user(%{})
    {:ok, view, _html} = login_view(conn, admin)
    select_users(view, [admin])

    view
    |> form("#user-delete-form")
    |> render_submit()

    assert has_element?(view, "#user-delete-modal [role='alert']", "当前用户或管理员不能删除")
    assert live_socket(view).assigns.active_modal == "user-delete"
    assert live_socket(view).assigns.selected_user_ids == [to_string(admin.user_id)]
    refute Repo.get!(SysUser, admin.user_id).deleted
    refute Repo.get!(SysUser, unrelated.user_id).deleted
  end

  @tag :integration
  test "批量删除包含非首选管理员角色时完整拒绝", %{conn: conn, admin: admin} do
    {:ok, ordinary} = create_user(%{})
    {:ok, protected} = create_user(%{"role_id" => admin.role_id})
    admin_role = Repo.get_by!(SysRole, role_key: "admin", deleted: false)
    RoleMembership.replace_user_roles([protected.user_id], [admin.role_id, admin_role.role_id])

    {:ok, view, _html} = login_view(conn, admin)
    select_users(view, [ordinary, protected])
    view |> form("#user-delete-form") |> render_submit()

    assert has_element?(view, "#user-delete-modal [role='alert']", "当前用户或管理员不能删除")
    assert live_socket(view).assigns.active_modal == "user-delete"
    refute Repo.get!(SysUser, ordinary.user_id).deleted
    refute Repo.get!(SysUser, protected.user_id).deleted

    assert RoleMembership.list_role_ids_for_user(protected.user_id) ==
             Enum.sort([admin.role_id, admin_role.role_id])
  end

  @tag :integration
  test "表单 ID 与当前选择不一致时拒绝删除并保留错误", %{conn: conn, admin: admin} do
    {:ok, selected} = create_user(%{})
    {:ok, other} = create_user(%{})
    {:ok, view, _html} = login_view(conn, admin)
    select_users(view, [selected])

    render_submit(view, "delete-users", %{"user-ids" => to_string(other.user_id)})

    assert has_element?(view, "#user-delete-modal [role='alert']", "与当前选择不一致")
    assert live_socket(view).assigns.active_modal == "user-delete"
    assert live_socket(view).assigns.selected_user_ids == [to_string(selected.user_id)]
    refute Repo.get!(SysUser, selected.user_id).deleted
    refute Repo.get!(SysUser, other.user_id).deleted
  end

  @tag :integration
  test "没有删除权限时伪造确认事件不会删除用户", %{conn: conn} do
    role = create_role(["user:read"])
    {:ok, reader} = create_user(%{"role_id" => role.role_id})
    {:ok, target} = create_user(%{})
    {:ok, view, _html} = login_view(conn, reader)
    render_click(view, "show-panel", %{"panel" => "users"})

    refute has_element?(view, "#user-delete-toolbar-action")

    render_click(view, "toggle-user-selection", %{
      "user-id" => to_string(target.user_id),
      "selected" => "true"
    })

    render_click(view, "open-user-delete")
    render_submit(view, "delete-users", %{"user-ids" => to_string(target.user_id)})

    assert live_socket(view).assigns.active_modal == nil
    refute Repo.get!(SysUser, target.user_id).deleted
  end

  @tag :integration
  test "MFA 过期后批量删除必须重新验证并确认", %{conn: conn, admin: admin} do
    {:ok, first} = create_user(%{})
    {:ok, second} = create_user(%{})
    {:ok, retained} = create_user(%{})
    [login_code, step_up_code | _] = enroll_required_mfa(admin)
    view = login_with_recovery(conn, admin, login_code)
    expire_recent_mfa(view)

    select_users(view, [first, second])
    assert has_element?(view, "#user-delete-form")

    view |> form("#user-delete-form") |> render_submit()

    assert has_element?(view, "#mfa-step-up-panel")
    refute has_element?(view, "#user-delete-modal[data-open='true']")

    assert MapSet.new(live_socket(view).assigns.selected_user_ids) ==
             MapSet.new([to_string(first.user_id), to_string(second.user_id)])

    refute Repo.get!(SysUser, first.user_id).deleted
    refute Repo.get!(SysUser, second.user_id).deleted

    render_click(view, "begin-liveview-step-up")
    assert has_element?(view, "#mfa-step-up-form")
    render_submit(view, "verify-liveview-step-up", %{"code" => step_up_code})
    assert render(view) =~ "二次认证已完成"

    # 验证成功不自动重放删除，必须重新打开确认框。
    refute Repo.get!(SysUser, first.user_id).deleted
    refute Repo.get!(SysUser, second.user_id).deleted
    render_click(view, "open-user-delete")
    view |> form("#user-delete-form") |> render_submit()

    assert Repo.get!(SysUser, first.user_id).deleted
    assert Repo.get!(SysUser, second.user_id).deleted
    refute Repo.get!(SysUser, retained.user_id).deleted
  end

  @tag :integration
  test "恢复的 AAL1 浏览器会话不能直接确认单用户删除", %{conn: conn, admin: admin} do
    {:ok, target} = create_user(%{})
    [login_code | _] = enroll_required_mfa(admin)
    view = login_with_recovery(conn, admin, login_code)

    assert_push_event(view, "persist-liveview-session", %{"refreshToken" => credential})

    response =
      post(build_conn(), "/auth/liveview-session", %{"refreshToken" => credential})

    assert json_response(response, 200)["data"]["stored"]
    [set_cookie] = get_resp_header(response, "set-cookie")
    cookie = set_cookie |> String.split(";", parts: 2) |> hd()

    {:ok, restored, _html} = live(put_req_header(build_conn(), "cookie", cookie), "/users")

    assert {:ok, %{authentication_level: "AAL1"}} =
             Auth.session_context(live_socket(restored).assigns.access_token)

    render_click(restored, "delete-user", %{"user-id" => to_string(target.user_id)})
    assert has_element?(restored, "#user-delete-form")
    restored |> form("#user-delete-form") |> render_submit()

    assert has_element?(restored, "#mfa-step-up-panel")
    refute Repo.get!(SysUser, target.user_id).deleted
  end

  defp enroll_required_mfa(user) do
    {:ok, initial} = Auth.login_plaintext(user.username, "Strong!123", true)
    {:ok, claims} = Token.verify(initial.token, Token.access_type())

    {:ok, enrollment} =
      Mfa.begin_enrollment(user.user_id, user.username, claims["client_id"], claims["sid"])

    {:ok, verification} =
      Mfa.verify_enrollment(
        user.user_id,
        enrollment.challenge_id,
        claims["client_id"],
        claims["sid"],
        Totp.code(enrollment.secret, System.system_time(:second))
      )

    Auth.logout(initial.refresh_token)
    assert {:ok, :ok} = Mfa.set_required(user.user_id, true)
    verification.recovery_codes
  end

  defp login_with_recovery(conn, user, code) do
    {:ok, view, _html} = live(conn, "/")
    render_submit(view, "login", login_params(user))
    assert has_element?(view, "#mfa-login-form")
    render_submit(view, "verify-login-mfa", %{"code" => code})
    assert authenticated?(live_socket(view).assigns)
    view
  end

  defp expire_recent_mfa(view) do
    {:ok, claims} = Token.verify(live_socket(view).assigns.access_token, Token.access_type())

    Repo.update!(
      Ecto.Changeset.change(Repo.get!(AuthSession, claims["sid"]),
        mfa_verified_at: DateTime.add(DateTime.utc_now(), -601, :second)
      )
    )
  end

  # 通过列表选择入口保留批量操作的真实 LiveView 事件顺序。
  defp select_users(view, users) do
    render_click(view, "show-panel", %{"panel" => "users"})

    for user <- users do
      render_click(view, "toggle-user-selection", %{
        "user-id" => to_string(user.user_id),
        "selected" => "true"
      })
    end

    render_click(view, "open-user-delete")
  end

  defp create_role(permissions) do
    role =
      %SysRole{}
      |> SysRole.changeset(%{
        role_name: unique("user_delete_role"),
        role_key: unique("user_delete_role_key"),
        role_sort: 1,
        data_scope: "ALL",
        dept_id_set: "",
        status: 1
      })
      |> Repo.insert!()

    for permission <- permissions do
      permission = Repo.get_by!(SysPermission, permission: permission)

      Repo.insert!(%SysRolePermission{
        role_id: role.role_id,
        permission_id: permission.permission_id
      })
    end

    PolicyCache.invalidate()
    role
  end
end
