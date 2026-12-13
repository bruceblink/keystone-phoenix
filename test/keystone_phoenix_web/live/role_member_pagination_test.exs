defmodule KeystonePhoenixWeb.RoleMemberPaginationTest do
  @moduledoc "用真实数据库检查角色成员两栏的服务端分页。"

  use KeystonePhoenixWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import KeystonePhoenixWeb.LiveAuthenticationTestSupport

  alias KeystonePhoenix.Authz.{PolicyCache, SysPermission, SysRolePermission}
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.User.SysUserRole
  alias KeystonePhoenixWeb.Live.AdminEvents.OrganizationRoleUsers
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback

  setup do
    ensure_captcha_config()
    disable_captcha()
    on_exit(&clear_config_cache/0)

    admin_role = role("分页管理员")

    for code <- ["role:read", "role:assign"] do
      permission = Repo.get_by!(SysPermission, permission: code)

      Repo.insert!(%SysRolePermission{
        role_id: admin_role.role_id,
        permission_id: permission.permission_id
      })
    end

    {:ok, admin} = create_user(%{"role_id" => admin_role.role_id})
    target = role("分页目标角色")

    for _ <- 1..10 do
      {:ok, user} = create_user(%{})
      Repo.insert!(%SysUserRole{user_id: user.user_id, role_id: target.role_id})
    end

    for _ <- 1..10, do: create_user(%{})

    PolicyCache.invalidate()
    {:ok, admin: admin, target: target}
  end

  @tag :integration
  test "两栏分页只加载当前页并保留独立页码", %{conn: conn, admin: admin, target: target} do
    {:ok, view, _html} = login_view(conn, admin)
    render_click(view, "show-panel", %{"panel" => "roles"})
    render_click(view, "select-role", %{"role-id" => to_string(target.role_id)})

    first = live_socket(view).assigns
    assert first.role_user_totals.allocated == 10
    assert length(first.allocated_role_user_rows) == 8
    first_ids = Enum.map(first.allocated_role_user_rows, & &1["userId"])
    assert render(view) =~ "已分配用户（10）"

    render_click(view, "paginate", %{"panel" => "role-users-allocated", "page" => "2"})
    second = live_socket(view).assigns
    assert second.page_nums["role-users-allocated"] == 2
    assert second.page_nums["role-users-unallocated"] == 1
    assert second.role_user_totals.allocated == 10
    assert length(second.allocated_role_user_rows) == 2
    assert Enum.all?(second.allocated_role_user_rows, &(&1["userId"] not in first_ids))

    unallocated_ids = Enum.map(second.unallocated_role_user_rows, & &1["userId"])
    render_click(view, "paginate", %{"panel" => "role-users-unallocated", "page" => "2"})
    other_page = live_socket(view).assigns
    assert other_page.page_nums["role-users-allocated"] == 2
    assert other_page.page_nums["role-users-unallocated"] == 2

    assert Enum.all?(
             other_page.unallocated_role_user_rows,
             &(&1["userId"] not in unallocated_ids)
           )

    render_click(view, "paginate", %{"panel" => "role-users-allocated", "page" => "99"})
    assert live_socket(view).assigns.page_nums["role-users-allocated"] == 2

    render_click(view, "close-role-users")
    assert live_socket(view).assigns.role_user_totals == %{allocated: 0, unallocated: 0}
  end

  @tag :integration
  test "成员读取被拒绝或目标消失时清除两栏旧数据", %{conn: conn, admin: admin, target: target} do
    {:ok, view, _html} = login_view(conn, admin)
    render_click(view, "show-panel", %{"panel" => "roles"})
    render_click(view, "select-role", %{"role-id" => target.role_id})
    render_click(view, "paginate", %{"panel" => "role-users-allocated", "page" => "2"})

    socket = live_socket(view)
    assert socket.assigns.allocated_role_user_rows != []
    assert socket.assigns.unallocated_role_user_rows != []
    assert socket.assigns.page_nums["role-users-allocated"] == 2

    denied = Phoenix.Component.assign(socket, permissions: [])

    assert {:noreply, rejected} =
             OrganizationRoleUsers.paginate(denied, "role-users-allocated", 1)

    assert_cleared_members(rejected.assigns, "permission_denied")

    Repo.update!(Ecto.Changeset.change(target, deleted: true))
    render_click(view, "paginate", %{"panel" => "role-users-allocated", "page" => "1"})

    assigns = live_socket(view).assigns
    assert_cleared_members(assigns, "resource_not_found")
    assert authenticated?(assigns)

    render_click(view, "select-role", %{"role-id" => target.role_id})
    assert_cleared_members(live_socket(view).assigns, "resource_not_found")
  end

  @tag :integration
  test "撤销管理员关联时保留成员列表并显示受保护错误", %{conn: conn, admin: admin} do
    admin_role = Repo.get_by!(SysRole, role_key: "admin", deleted: false)
    {:ok, protected} = create_user(%{})
    Repo.insert!(%SysUserRole{user_id: protected.user_id, role_id: admin_role.role_id})

    {:ok, view, _html} = login_view(conn, admin)
    render_click(view, "show-panel", %{"panel" => "roles"})
    render_click(view, "select-role", %{"role-id" => admin_role.role_id})
    before = live_socket(view).assigns

    assert before.selected_role_id == admin_role.role_id
    render_click(view, "unassign-role-user", %{"user-id" => protected.user_id})
    after_revoke = live_socket(view).assigns

    assert Feedback.code(after_revoke.role_user_feedback) == "role_protected"
    assert Feedback.message(after_revoke.role_user_feedback) == "系统管理员角色关联不能撤销"
    assert after_revoke.allocated_role_user_rows == before.allocated_role_user_rows
    assert after_revoke.role_user_totals == before.role_user_totals
    assert Repo.get_by!(SysUserRole, user_id: protected.user_id, role_id: admin_role.role_id)
  end

  @tag :integration
  test "停用系统管理员角色时显示受保护错误", %{conn: conn, admin: admin} do
    admin_role = Repo.get_by!(SysRole, role_key: "admin", deleted: false)
    permission = Repo.get_by!(SysPermission, permission: "role:update")

    Repo.insert!(%SysRolePermission{
      role_id: admin.role_id,
      permission_id: permission.permission_id
    })

    PolicyCache.invalidate()
    {:ok, view, _html} = login_view(conn, admin)
    render_click(view, "show-panel", %{"panel" => "roles"})
    render_click(view, "toggle-role-status", %{"role-id" => admin_role.role_id, "status" => "0"})

    assert Feedback.code(live_socket(view).assigns.role_feedback) == "role_protected"
    assert Repo.get!(SysRole, admin_role.role_id) == admin_role
  end

  defp assert_cleared_members(assigns, code) do
    assert assigns.selected_role_id == ""
    assert assigns.selected_role_name == ""
    assert assigns.allocated_role_user_rows == []
    assert assigns.unallocated_role_user_rows == []
    assert assigns.role_user_totals == %{allocated: 0, unallocated: 0}
    assert assigns.page_nums["role-users-allocated"] == 1
    assert assigns.page_nums["role-users-unallocated"] == 1
    assert Feedback.code(assigns.role_feedback) == code
  end

  defp role(label) do
    suffix = System.unique_integer([:positive])

    %SysRole{}
    |> SysRole.changeset(%{
      role_name: "#{label}#{suffix}",
      role_key: "member_page_#{suffix}",
      role_sort: 1,
      data_scope: "ALL",
      dept_id_set: "",
      status: 1
    })
    |> Repo.insert!()
  end
end
