defmodule KeystonePhoenix.Authz.ListScopeStorageTest do
  # No implicit checkout: each test controls only its own sandbox connection.
  use ExUnit.Case, async: true

  alias Ecto.Adapters.SQL.Sandbox
  alias KeystonePhoenix.{Department, Identity, Repo, Role, User}
  alias KeystonePhoenix.Authz.Principal
  alias KeystonePhoenix.Department.SysDept
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenixWeb.Live.AdminReadSupport

  test "failed role resolution is not a successful empty scoped list" do
    subject = %Principal{
      subject_id: Identity.v7(),
      scope_subject_id: Identity.v7(),
      permissions: ["user:read", "user:export", "department:read"],
      role_lookup: {:error, :authorization_unavailable}
    }

    assert_unavailable(subject)

    socket = %Phoenix.LiveView.Socket{
      assigns: %{current_user: subject, permissions: subject.permissions}
    }

    assert {:error, :authorization_unavailable} = AdminReadSupport.users(socket)
    assert {:error, :authorization_unavailable} = AdminReadSupport.users_page(socket)
    assert {:error, :authorization_unavailable} = AdminReadSupport.departments(socket)
  end

  test "active-role storage failure is distinct from an empty role set" do
    subject =
      Principal.from_user(%{
        role_id: Identity.v7(),
        permissions: ["user:export"]
      })

    assert Principal.roles_available?(subject)
    assert_unavailable(subject)
  end

  test "a successfully read empty role set still returns empty scoped results" do
    assert :ok = Sandbox.checkout(Repo)

    subject =
      Principal.from_user(%{
        role_id: Identity.v7(),
        permissions: ["user:export"]
      })

    assert %{rows: [], total: 0} = User.list_users(%{}, subject)
    assert {:ok, %{rows: [], total: 0}} = User.list_users_for_export(%{}, subject)
    assert [] = Department.list_depts(%{}, subject)
    assert [] = Department.list_dropdown(subject)
    assert %{rows: [], total: 0} = Role.list_allocated_users(Identity.v7(), %{}, subject)
    assert %{rows: [], total: 0} = Role.list_unallocated_users(Identity.v7(), %{}, subject)
  end

  test "department-tree failure after a successful role read is authorization unavailability" do
    assert :ok = Sandbox.checkout(Repo)

    role = insert_role("DEPARTMENT_AND_CHILDREN")

    dept =
      %SysDept{}
      |> SysDept.changeset(%{dept_name: "Scope fixture", status: 1})
      |> Repo.insert!()

    actor = Principal.from_user(%{role_id: role.role_id, dept_id: dept.dept_id})
    assert [%{"deptId" => id}] = Department.list_depts(%{}, actor)
    assert id == dept.dept_id

    with_release_after_role_read("sys_dept", fn ->
      assert {:error, :authorization_unavailable} = Department.list_depts(%{}, actor)
    end)
  end

  test "row query failure after a successful global scope read is ordinary service unavailability" do
    assert :ok = Sandbox.checkout(Repo)
    role = insert_role("ALL")
    actor = Principal.from_user(%{role_id: role.role_id})

    assert %{rows: _, total: _} = User.list_users(%{}, actor)

    with_release_after_role_read("sys_user", fn ->
      assert {:error, :service_unavailable} = User.list_users(%{}, actor)
    end)
  end

  test "scoped audit-actor projection retains unavailable authorization" do
    subject = Principal.from_user(%{role_id: Identity.v7()})
    assert Principal.roles_available?(subject)

    assert {:error, :authorization_unavailable} =
             KeystonePhoenix.Authz.QueryScope.read(fn ->
               User.list_users_by_ids_scoped([Identity.v7()], subject)
             end)
  end

  test "HTTP list actions preserve authorization errors rather than return a successful empty page" do
    # Exercise controller response mapping after the request guard has supplied
    # its principal. This is a controller unit test, not a router login test.
    subject = Principal.from_user(%{role_id: Identity.v7()})

    for {controller, action} <- [
          {KeystonePhoenixWeb.UserController, :list},
          {KeystonePhoenixWeb.DepartmentController, :list},
          {KeystonePhoenixWeb.DepartmentController, :dropdown}
        ] do
      conn = Phoenix.ConnTest.build_conn() |> Plug.Conn.assign(:current_user, subject)
      response = apply(controller, action, [conn, %{}])
      assert response.status == 503

      assert get_in(Jason.decode!(response.resp_body), ["error", "code"]) ==
               "authorization_unavailable"
    end
  end

  test "scoped details distinguish failed role lookup from a successful miss" do
    id = Identity.v7()

    subject = %Principal{
      subject_id: id,
      scope_subject_id: id,
      role_lookup: {:error, :authorization_unavailable}
    }

    assert {:error, :authorization_unavailable} = User.get_user(id, subject)
    assert {:error, :authorization_unavailable} = Department.get_dept(id, subject)

    assert :ok = Sandbox.checkout(Repo)
    empty = Principal.from_user(%{role_id: Identity.v7()})
    assert {:error, :not_found} = User.get_user(id, empty)
    assert {:error, :not_found} = Department.get_dept(id, empty)
    assert {:error, :not_found} = User.get_user("invalid", subject)
  end

  test "scoped detail row query failure after policy lookup is service unavailability" do
    assert :ok = Sandbox.checkout(Repo)
    role = insert_role("ALL")
    actor = Principal.from_user(%{role_id: role.role_id})
    id = Identity.v7()
    assert {:error, :not_found} = User.get_user(id, actor)

    with_release_after_role_read("sys_user", fn ->
      assert {:error, :service_unavailable} = User.get_user(id, actor)
    end)
  end

  test "department detail preserves a failed department tree lookup" do
    assert :ok = Sandbox.checkout(Repo)
    role = insert_role("DEPARTMENT_AND_CHILDREN")

    dept =
      %SysDept{}
      |> SysDept.changeset(%{dept_name: "Detail fixture", status: 1, order_num: 1})
      |> Repo.insert!()

    actor = Principal.from_user(%{role_id: role.role_id, dept_id: dept.dept_id})
    assert {:ok, _} = Department.get_dept(dept.dept_id, actor)

    with_release_after_role_read("sys_dept", fn ->
      assert {:error, :authorization_unavailable} = Department.get_dept(dept.dept_id, actor)
    end)
  end

  test "user detail and avatar controller actions return 503 for unavailable scoped reads" do
    id = Identity.v7()
    actor = %{user_id: id, role_id: Identity.v7()}

    for {controller, action, params} <- [
          {KeystonePhoenixWeb.UserController, :show, %{"user_id" => id}},
          {KeystonePhoenixWeb.ProfileController, :update_avatar, %{"avatar" => "unused"}}
        ] do
      conn = Phoenix.ConnTest.build_conn() |> Plug.Conn.assign(:current_user, actor)
      response = apply(controller, action, [conn, params])
      assert response.status == 503

      assert get_in(Jason.decode!(response.resp_body), ["error", "code"]) ==
               "authorization_unavailable"
    end
  end

  test "scoped detail projection rejects unavailable audit actor scope" do
    assert :ok = Sandbox.checkout(Repo)
    role = insert_role("ALL")

    user =
      %User.SysUser{}
      |> User.SysUser.create_changeset(%{
        username: "detail_#{System.unique_integer([:positive])}",
        password: "test-password-123"
      })
      |> Repo.insert!()

    detail = %{user | creator_id: user.user_id}
    actor = Principal.from_user(%{role_id: role.role_id})
    assert {:ok, %{"creatorName" => name}} = User.Presentation.scoped_detail(detail, actor)
    assert name == user.username

    unavailable = %{actor | role_lookup: {:error, :authorization_unavailable}}

    assert {:error, :authorization_unavailable} =
             User.Presentation.scoped_detail(detail, unavailable)

    assert {:error, :authorization_required} = User.Presentation.scoped_detail(detail, nil)
  end

  test "HTTP detail maps ordinary row storage failure to service unavailable" do
    assert :ok = Sandbox.checkout(Repo)
    role = insert_role("ALL")
    actor = Principal.from_user(%{role_id: role.role_id})
    conn = Phoenix.ConnTest.build_conn() |> Plug.Conn.assign(:current_user, actor)

    with_release_after_role_read("sys_user", fn ->
      response = KeystonePhoenixWeb.UserController.show(conn, %{"user_id" => Identity.v7()})
      assert response.status == 503

      assert get_in(Jason.decode!(response.resp_body), ["error", "code"]) ==
               "service_unavailable"
    end)
  end

  test "unavailable edit authorization clears old detail data without opening a modal" do
    id = Identity.v7()

    subject = %Principal{
      subject_id: id,
      scope_subject_id: id,
      role_lookup: {:error, :authorization_unavailable}
    }

    socket = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: subject,
        permissions: ["user:update", "department:update"],
        user_rows: [%{"userId" => id}],
        user_total: 1,
        selected_user_ids: [id],
        user_form: %{"userId" => id},
        dept_rows: [%{"deptId" => id}],
        dept_form: %{"deptId" => id},
        page_nums: %{"users" => 2},
        active_modal: "user"
      }
    }

    alias KeystonePhoenixWeb.Live.AdminEvents.ScopedDetails
    alias KeystonePhoenixWeb.Live.AdminPages.Forms
    assert {:noreply, rejected} = ScopedDetails.edit_user(socket, id)
    assert rejected.assigns.user_rows == []
    assert rejected.assigns.user_form == Forms.empty_user_form()
    assert rejected.assigns.selected_user_ids == []
    assert rejected.assigns.active_modal == nil
    assert rejected.assigns.dept_rows == socket.assigns.dept_rows

    socket = Phoenix.Component.assign(socket, :active_modal, "dept")
    assert {:noreply, rejected} = ScopedDetails.edit_department(socket, id)
    assert rejected.assigns.dept_rows == []
    assert rejected.assigns.dept_form == Forms.empty_dept_form()
    assert rejected.assigns.active_modal == nil
    assert rejected.assigns.user_rows == socket.assigns.user_rows
  end

  defp assert_unavailable(subject) do
    assert {:error, :authorization_unavailable} = User.list_users(%{}, subject)
    assert {:error, :authorization_unavailable} = User.list_users_for_export(%{}, subject)
    assert {:error, :authorization_unavailable} = Department.list_depts(%{}, subject)
    assert {:error, :authorization_unavailable} = Department.list_dropdown(subject)

    assert {:error, :authorization_unavailable} =
             Role.list_allocated_users(Identity.v7(), %{}, subject)

    assert {:error, :authorization_unavailable} =
             Role.list_unallocated_users(Identity.v7(), %{"include" => "identity"}, subject)
  end

  defp insert_role(scope) do
    %SysRole{}
    |> SysRole.changeset(%{
      role_key: "list_scope_#{System.unique_integer([:positive])}",
      role_name: "Scope fixture",
      role_sort: 1,
      data_scope: scope,
      status: 1
    })
    |> Repo.insert!()
  end

  defp with_release_after_role_read(target, fun) do
    owner = self()
    ref = make_ref()
    handler = {__MODULE__, ref}
    event = Repo.config()[:telemetry_prefix] ++ [:query]

    assert :ok =
             :telemetry.attach(
               handler,
               event,
               &__MODULE__.release_connection/4,
               {owner, ref, target}
             )

    try do
      fun.()
      assert_receive {^ref, :connection_released, :ok}
      assert_receive {^ref, :target_read_failed}
    after
      :telemetry.detach(handler)
    end
  end

  @doc false
  def release_connection(_event, _measurements, metadata, {owner, ref, target}) do
    if self() == owner and metadata.repo == Repo do
      case {metadata.source, metadata.result} do
        {"sys_role", {:ok, _rows}} ->
          send(owner, {ref, :connection_released, Sandbox.checkin(Repo)})

        {^target, {:error, error}}
        when is_struct(error, DBConnection.OwnershipError) or
               is_struct(error, DBConnection.ConnectionError) ->
          send(owner, {ref, :target_read_failed})

        _ ->
          :ok
      end
    end
  end
end
