defmodule KeystonePhoenix.Authz.TargetScopeStorageTest do
  # The first three tests omit checkout; the department-tree test owns and
  # releases only its own sandbox connection after a successful role read.
  use ExUnit.Case, async: true

  alias Ecto.Adapters.SQL.Sandbox
  alias KeystonePhoenix.{Authz, Identity, Permission, Repo}
  alias KeystonePhoenix.Authz.{PolicyStore, Principal}
  alias KeystonePhoenix.Department.SysDept
  alias KeystonePhoenix.Role.SysRole

  test "target reads distinguish storage unavailability from a negative decision" do
    subject = Principal.from_user(%{role_id: Identity.v7()})
    target_id = Identity.v7()

    assert Principal.roles_available?(subject)

    assert {:error, :authorization_unavailable} =
             Permission.scope_decision(subject, :user, target_id)

    assert {:error, :authorization_unavailable} =
             PolicyStore.scope_decision(subject, :user, target_id)

    assert {:error, :authorization_unavailable} =
             Authz.authorize_scope(subject, :user, target_id)

    assert {:error, :data_scope_denied} =
             Authz.authorize_scope(subject, :user, "not-a-uuid")

    assert {:error, :data_scope_denied} = Authz.authorize_scope(subject, :users, [])
    refute Authz.scope_allowed?(subject, :user, target_id)

    assert {:error, :authorization_unavailable} =
             Authz.authorize_scope(subject, :users, [target_id])

    assert {:error, :authorization_unavailable} =
             Authz.authorize_scope(subject, :user_update, target_id, %{attrs: %{}})
  end

  test "combined domain authorization retains a downstream scope error" do
    subject =
      Principal.from_user(%{
        role_id: Identity.v7(),
        permissions: ["user:read"]
      })

    assert Authz.allowed?(subject, "user:read")
    target_id = Identity.v7()

    assert {:error, :authorization_unavailable} =
             Authz.authorize(subject, "user:read", target_id, %{scope: :user})
  end

  test "active-role reads propagate storage unavailability" do
    subject = Principal.from_user(%{role_id: Identity.v7()})
    department_id = Identity.v7()

    assert Principal.roles_available?(subject)

    assert {:error, :authorization_unavailable} =
             Authz.authorize_scope(subject, :dept, department_id)

    assert {:error, :authorization_unavailable} =
             Authz.authorize_scope(subject, :dept_create, department_id)

    assert {:error, :authorization_unavailable} =
             Authz.authorize_scope(subject, :dept_update, {department_id, nil})

    refute Permission.data_scope_allowed?(subject, :dept, department_id)
    assert :ok = Authz.authorize_scope(subject, :none, nil)
  end

  test "department tree read retains a connection failure after successful role lookup" do
    assert :ok = Sandbox.checkout(Repo)

    role =
      %SysRole{}
      |> SysRole.changeset(%{
        role_key: "tree_storage_#{System.unique_integer([:positive])}",
        role_name: "Tree scope fixture",
        role_sort: 1,
        data_scope: "DEPARTMENT_AND_CHILDREN",
        status: 1
      })
      |> Repo.insert!()

    parent =
      %SysDept{}
      |> SysDept.changeset(%{dept_name: "Parent fixture", status: 1})
      |> Repo.insert!()

    child =
      %SysDept{}
      |> SysDept.changeset(%{
        dept_name: "Child fixture",
        parent_id: parent.dept_id,
        ancestors: parent.dept_id,
        status: 1
      })
      |> Repo.insert!()

    subject = Principal.from_user(%{role_id: role.role_id, dept_id: parent.dept_id})
    assert :ok = Authz.authorize_scope(subject, :dept, child.dept_id)

    # Release only this test process's checked-out sandbox connection after
    # the active-role query returns; do not change shared pool or DB settings.
    owner = self()
    ref = make_ref()
    handler = {__MODULE__, ref}
    event = Repo.config()[:telemetry_prefix] ++ [:query]

    assert :ok =
             :telemetry.attach(
               handler,
               event,
               &__MODULE__.release_after_role_read/4,
               {owner, ref}
             )

    try do
      assert {:error, :authorization_unavailable} =
               Authz.authorize_scope(subject, :dept, child.dept_id)

      assert_receive {^ref, :connection_released, :ok}
      assert_receive {^ref, :department_read_failed}
    after
      :telemetry.detach(handler)
    end
  end

  @doc false
  def release_after_role_read(_event, _measurements, metadata, {owner, ref}) do
    if self() == owner and metadata.repo == Repo do
      case {metadata.source, metadata.result} do
        {"sys_role", {:ok, _rows}} ->
          send(owner, {ref, :connection_released, Sandbox.checkin(Repo)})

        {"sys_dept", {:error, error}}
        when is_struct(error, DBConnection.OwnershipError) or
               is_struct(error, DBConnection.ConnectionError) ->
          send(owner, {ref, :department_read_failed})

        _ ->
          :ok
      end
    end
  end
end
