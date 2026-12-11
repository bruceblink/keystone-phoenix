defmodule KeystonePhoenixWeb.Live.AdminDataScopeTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import KeystonePhoenixWeb.LiveAuthenticationTestSupport

  alias KeystonePhoenix.Auth.Session
  alias KeystonePhoenix.Authz.{PolicyCache, SysPermission, SysRolePermission}
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.User
  alias KeystonePhoenixWeb.Live.AdminReadSupport
  alias KeystonePhoenixWeb.Live.AdminSupport
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback
  alias KeystonePhoenixWeb.LoginLive

  setup do
    ensure_captcha_config()
    disable_captcha()

    on_exit(fn ->
      clear_config_cache()
      PolicyCache.invalidate()
    end)

    :ok
  end

  test "permission manager with restricted scope cannot read other users or global panels", %{
    conn: conn
  } do
    {actor, role} = create_scoped_user()
    Repo.update!(Ecto.Changeset.change(role, data_scope: "DEPARTMENT"))
    {_inside, outside} = insert_test_departments()
    {:ok, peer} = create_user(%{"dept_id" => actor.dept_id})
    {:ok, other} = create_user(%{"dept_id" => outside.dept_id})

    assert peer.dept_id == actor.dept_id
    assert other.dept_id == outside.dept_id
    refute peer.dept_id == other.dept_id

    grant(role, ~w(permission:manage user:read department:read config:read server:read role:read))

    {:ok, view, _html} = login_view(conn, actor)
    socket = live_socket(view)

    assert AdminSupport.admin_socket?(socket)
    assert socket.assigns.panel_access["users"]
    refute socket.assigns.panel_access["configs"]
    refute socket.assigns.panel_access["roles"]
    refute socket.assigns.panel_access["monitor"]
    assert socket.assigns.config_rows == []
    assert socket.assigns.role_rows == []
    assert Enum.map(socket.assigns.dept_rows, & &1["deptId"]) == [actor.dept_id]

    assert_ids(socket.assigns.user_rows, actor, peer, other)

    render_click(view, "show-panel", %{"panel" => "users"})
    render_click(view, "refresh-users")
    socket = live_socket(view)

    assert_ids(socket.assigns.user_rows, actor, peer, other)

    assert {:ok, page} = AdminReadSupport.users_page(socket, %{"pageSize" => 100})
    assert page.total == User.list_users(%{}, actor).total
    assert_ids(page.rows, actor, peer, other)

    assert {:error, :data_scope_denied} = AdminReadSupport.configs(socket)
    assert {:error, :data_scope_denied} = AdminReadSupport.roles(socket)
    assert {:error, :data_scope_denied} = AdminReadSupport.role_users(role.role_id, socket, 8)

    assert {:error, :data_scope_denied} =
             AdminReadSupport.role_users_page(role.role_id, socket, "role-users-allocated", 1, 8)

    render_click(view, "show-panel", %{"panel" => "configs"})
    assert live_socket(view).assigns.active_panel == "users"
  end

  test "permission management alone does not grant any management resource read", %{conn: conn} do
    {actor, role} = create_scoped_user()
    grant(role, ["permission:manage"])

    {:ok, view, _html} = login_view(conn, actor)
    socket = live_socket(view)

    assert AdminSupport.admin_socket?(socket)
    refute socket.assigns.panel_access["users"]
    refute socket.assigns.panel_access["configs"]
    refute socket.assigns.panel_access["monitor"]
    assert socket.assigns.user_rows == []
    assert socket.assigns.dept_rows == []
    assert socket.assigns.config_rows == []
    assert {:error, :permission_denied} = AdminReadSupport.users_page(socket)
    assert {:error, :permission_denied} = AdminReadSupport.departments(socket)
    assert {:error, :permission_denied} = AdminReadSupport.configs(socket)
    assert {:error, :permission_denied} = AdminReadSupport.role_users(role.role_id, socket, 8)
    assert socket.assigns.active_panel == "profile"
  end

  test "job completion validates the live session before reading results", %{conn: conn} do
    {actor, role} = create_scoped_user()
    grant(role, ["job:read"])

    {:ok, view, _html} = login_view(conn, actor)
    render_async(view)
    request = make_ref()
    job_id = KeystonePhoenix.Identity.v7()

    socket =
      Phoenix.Component.assign(live_socket(view), pending_admin_jobs: %{request => job_id})

    # 未登记消息不能触发当前登录的重新认证或修改页面状态。
    assert {:noreply, ^socket} =
             LoginLive.handle_info({:admin_job_finished, make_ref(), job_id, :ok}, socket)

    assert :ok = Session.revoke_account(actor.user_id)

    assert {:noreply, expired} =
             LoginLive.handle_info({:admin_job_finished, request, job_id, :ok}, socket)

    assert authentication_cleared?(expired.assigns)
    assert expired.assigns.pending_admin_jobs == %{}
    assert expired.assigns.job_rows == []
    assert expired.assigns.job_log_rows == []
  end

  test "cached user details are reloaded and discarded after a department change", %{conn: conn} do
    {actor, role} = create_scoped_user()
    Repo.update!(Ecto.Changeset.change(role, data_scope: "DEPARTMENT"))
    {_inside, outside} = insert_test_departments()
    {:ok, target} = create_user(%{"dept_id" => actor.dept_id})

    grant(role, ~w(permission:manage user:read user:update))

    {:ok, view, _html} = login_view(conn, actor)
    render_click(view, "show-panel", %{"panel" => "users"})
    assert Enum.any?(live_socket(view).assigns.user_rows, &(&1["userId"] == target.user_id))

    target = Repo.update!(Ecto.Changeset.change(target, nickname: "最新资料"))
    render_click(view, "edit-user", %{"user-id" => target.user_id})
    assert live_socket(view).assigns.user_form["nickname"] == "最新资料"

    Repo.update!(Ecto.Changeset.change(target, dept_id: outside.dept_id))
    render_click(view, "edit-user", %{"user-id" => target.user_id})
    assigns = live_socket(view).assigns

    assert assigns.active_modal == nil
    assert assigns.user_form == AdminSupport.empty_user_form()
    refute Enum.any?(assigns.user_rows, &(&1["userId"] == target.user_id))
    assert Feedback.code(assigns.user_feedback) == "resource_not_found"
    assert authenticated?(assigns)
  end

  test "cached department details are discarded after a subtree move", %{conn: conn} do
    {actor, role} = create_scoped_user()
    Repo.update!(Ecto.Changeset.change(role, data_scope: "DEPARTMENT_AND_CHILDREN"))
    {child, outside} = insert_test_departments()

    child =
      Repo.update!(
        Ecto.Changeset.change(child, parent_id: actor.dept_id, ancestors: actor.dept_id)
      )

    grant(role, ~w(permission:manage department:read department:update))

    {:ok, view, _html} = login_view(conn, actor)
    render_click(view, "show-panel", %{"panel" => "depts"})
    assert Enum.any?(live_socket(view).assigns.dept_rows, &(&1["deptId"] == child.dept_id))

    render_click(view, "edit-dept", %{"dept-id" => child.dept_id})
    assert live_socket(view).assigns.dept_form["deptId"] == child.dept_id

    Repo.update!(
      Ecto.Changeset.change(child, parent_id: outside.dept_id, ancestors: outside.dept_id)
    )

    render_click(view, "edit-dept", %{"dept-id" => child.dept_id})
    assigns = live_socket(view).assigns

    assert assigns.active_modal == nil
    assert assigns.dept_form == AdminSupport.empty_dept_form()
    refute Enum.any?(assigns.dept_rows, &(&1["deptId"] == child.dept_id))
    assert Feedback.code(assigns.dept_feedback) == "resource_not_found"
    assert authenticated?(assigns)
  end

  defp grant(role, codes) do
    for code <- codes do
      permission = Repo.get_by!(SysPermission, permission: code)

      Repo.insert!(%SysRolePermission{
        role_id: role.role_id,
        permission_id: permission.permission_id
      })
    end

    PolicyCache.invalidate()
  end

  defp assert_ids(rows, actor, peer, other) do
    ids = Enum.map(rows, & &1["userId"])
    assert actor.user_id in ids
    assert peer.user_id in ids
    refute other.user_id in ids
  end
end
