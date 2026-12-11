defmodule KeystonePhoenixWeb.Live.AdminDataScopeTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import KeystonePhoenixWeb.LiveAuthenticationTestSupport

  alias KeystonePhoenix.Auth.Session
  alias KeystonePhoenix.Authz.{PolicyCache, SysPermission, SysRolePermission}
  alias KeystonePhoenix.Notice
  alias KeystonePhoenix.Notice.SysNotice
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Config.SysConfig
  alias KeystonePhoenixWeb.Live.AdminEvents.ResourceDetails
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

  test "cached owner notice is denied after ownership changes", %{conn: conn} do
    {actor, role} = create_scoped_user()
    Repo.update!(Ecto.Changeset.change(role, data_scope: "OWNER"))
    {:ok, other} = create_user(%{})
    grant(role, ~w(permission:manage notice:read notice:create notice:update))

    {:ok, notice} =
      Notice.create_notice(
        %{"noticeTitle" => "原公告", "noticeContent" => "原内容", "noticeType" => "NOTICE"},
        authorization: %{
          principal: Map.put(actor, :permissions, ["notice:create"])
        }
      )

    {:ok, view, _html} = login_view(conn, actor)
    render_click(view, "show-panel", %{"panel" => "notices"})

    assert Enum.any?(live_socket(view).assigns.notice_rows, &(&1["noticeId"] == notice.notice_id))

    notice =
      Repo.update!(Ecto.Changeset.change(notice, notice_content: "最新内容"))

    render_click(view, "edit-notice", %{"notice-id" => notice.notice_id})
    assert live_socket(view).assigns.notice_form["noticeContent"] == "最新内容"

    Repo.update!(Ecto.Changeset.change(notice, owner_id: other.user_id))
    render_click(view, "edit-notice", %{"notice-id" => notice.notice_id})
    assigns = live_socket(view).assigns

    assert assigns.active_modal == nil
    assert assigns.notice_form == AdminSupport.empty_notice_form()
    refute Enum.any?(assigns.notice_rows, &(&1["noticeId"] == notice.notice_id))
    assert Feedback.code(assigns.notice_feedback) == "resource_not_found"
    assert Repo.get!(SysNotice, notice.notice_id).owner_id == other.user_id
    assert authenticated?(assigns)
  end

  test "global detail reads require the domain resource scope even with cached rows", %{
    conn: conn
  } do
    {actor, role} = create_scoped_user()
    Repo.update!(Ecto.Changeset.change(role, data_scope: "SELF"))

    grant(
      role,
      ~w(permission:manage config:read post:read dictionary:read role:read menu:read)
    )

    {:ok, view, _html} = login_view(conn, actor)
    socket = live_socket(view)
    id = KeystonePhoenix.Identity.v7()

    for {kind, rows_key, id_key} <- [
          {:config, :config_rows, "configId"},
          {:post, :post_rows, "postId"},
          {:dict_type, :dict_type_rows, "dictId"},
          {:dict_data, :dict_data_rows, "dictCode"},
          {:role, :role_rows, "roleId"},
          {:menu, :menu_rows, "menuId"}
        ] do
      cached = Phoenix.Component.assign(socket, [{rows_key, [%{id_key => id}]}])

      assert {:error, :data_scope_denied} = ResourceDetails.read(cached, kind, id)

      rejected = ResourceDetails.reject(cached, kind, id, :data_scope_denied)
      assert rejected.assigns[rows_key] == []
      assert rejected.assigns.active_modal == nil
    end
  end

  test "configuration details reload current data rather than the cached value", %{conn: conn} do
    {actor, role} = create_scoped_user()
    grant(role, ~w(permission:manage config:read config:update))

    config =
      %SysConfig{}
      |> SysConfig.changeset(%{
        config_name: "详情测试配置",
        config_key: unique("detail_config"),
        config_value: "old",
        is_allow_change: true
      })
      |> Repo.insert!()

    {:ok, view, _html} = login_view(conn, actor)
    render_click(view, "show-panel", %{"panel" => "configs"})
    assert Enum.any?(live_socket(view).assigns.config_rows, &(&1["configId"] == config.config_id))

    Repo.update!(Ecto.Changeset.change(config, config_value: "current"))
    render_click(view, "edit-config", %{"config-id" => config.config_id})
    assert live_socket(view).assigns.config_form["configValue"] == "current"

    Repo.update!(Ecto.Changeset.change(config, deleted: true))
    render_click(view, "edit-config", %{"config-id" => config.config_id})
    assigns = live_socket(view).assigns

    assert assigns.active_modal == nil
    assert assigns.config_form == AdminSupport.empty_config_form()
    refute Enum.any?(assigns.config_rows, &(&1["configId"] == config.config_id))
    assert Feedback.code(assigns.config_feedback) == "resource_not_found"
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
