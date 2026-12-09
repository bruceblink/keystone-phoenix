defmodule KeystonePhoenixWeb.MultiRoleAuthenticationTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import KeystonePhoenixWeb.LiveAuthenticationTestSupport

  alias KeystonePhoenix.Auth
  alias KeystonePhoenix.Authz.{PolicyCache, SysPermission, SysRolePermission}
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.User.SysUser
  alias KeystonePhoenix.User.SysUserRole

  setup do
    ensure_captcha_config()
    disable_captcha()

    on_exit(fn ->
      clear_config_cache()
      PolicyCache.invalidate()
    end)

    {user, preferred} = create_scoped_user()
    Repo.update!(Ecto.Changeset.change(preferred, data_scope: "SELF"))
    {_first, other_department} = insert_test_departments()

    secondary =
      %SysRole{}
      |> SysRole.changeset(%{
        role_name: unique("Live 次要角色"),
        role_key: unique("live_secondary_scope"),
        role_sort: 11,
        data_scope: "CUSTOM",
        dept_id_set: user.dept_id,
        status: 1
      })
      |> Repo.insert!()

    permission = Repo.get_by!(SysPermission, permission: "user:read")

    for role_id <- [preferred.role_id, secondary.role_id] do
      Repo.insert!(%SysUserRole{user_id: user.user_id, role_id: role_id})

      Repo.insert!(%SysRolePermission{
        role_id: role_id,
        permission_id: permission.permission_id
      })
    end

    PolicyCache.invalidate()

    {:ok, user: user, secondary: secondary, other_department: other_department}
  end

  test "secondary role scope change invalidates the authorization snapshot", ctx do
    assert_policy_change_expires(ctx, data_scope: "SELF")
  end

  test "secondary custom department change invalidates the authorization snapshot", ctx do
    assert_policy_change_expires(ctx, dept_id_set: ctx.other_department.dept_id)
  end

  test "disabling a secondary role invalidates the unchanged permission union", ctx do
    assert_policy_change_expires(ctx, status: 0)
  end

  test "secondary role display-only changes preserve the session", ctx do
    {:ok, view, _html} = login_view(ctx.conn, ctx.user)
    render_async(view)

    Repo.update!(
      Ecto.Changeset.change(ctx.secondary, role_name: unique("更新显示名"), role_sort: 12)
    )

    render_submit(view, "save-profile", %{"nickname" => "允许保存"})

    assert authenticated?(live_socket(view).assigns)
    assert Repo.get!(SysUser, ctx.user.user_id).nickname == "允许保存"
  end

  defp assert_policy_change_expires(ctx, attrs) do
    {:ok, view, _html} = login_view(ctx.conn, ctx.user)
    render_async(view)
    before = Repo.get!(SysUser, ctx.user.user_id)
    before_authorization = Auth.current_login_authorization(before)

    # 模拟未递增账号权限版本的角色元数据变更，专门验收连接内快照防御。
    Repo.update!(Ecto.Changeset.change(ctx.secondary, attrs))

    after_user = Repo.get!(SysUser, ctx.user.user_id)
    after_authorization = Auth.current_login_authorization(after_user)
    assert after_user.role_id == before.role_id
    assert after_user.permission_version == before.permission_version
    assert after_authorization["permissions"] == before_authorization["permissions"]
    assert "user:read" in after_authorization["permissions"]

    html = render_submit(view, "save-profile", %{"nickname" => "不应保存"})

    assert_expired(view, html)
    assert Repo.get!(SysUser, ctx.user.user_id).nickname == before.nickname
  end
end
