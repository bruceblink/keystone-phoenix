defmodule KeystonePhoenix.Authz.DomainScopeStorageTest do
  # Most cases omit checkout. The role assignment test releases its own
  # sandbox connection only after a successful resource scope read.
  use ExUnit.Case, async: true

  alias KeystonePhoenix.Authz.Principal
  alias Ecto.Adapters.SQL.Sandbox
  alias KeystonePhoenix.Identity
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.Role.Authorization, as: RoleAuthorization
  alias KeystonePhoenix.User.Authorization, as: UserAuthorization
  alias KeystonePhoenix.Department.Authorization, as: DepartmentAuthorization

  test "user command authorization preserves unavailable target scope" do
    subject =
      Principal.from_user(%{
        role_id: Identity.v7(),
        permissions: ["user:create", "user:update", "user:delete", "user:reset-password"]
      })

    assert Principal.roles_available?(subject)
    target = Identity.v7()
    options = [authorization: %{principal: subject}]

    assert {:error, :authorization_unavailable} =
             UserAuthorization.authorize_create(%{}, options)

    assert {:error, :authorization_unavailable} =
             UserAuthorization.authorize_update(target, %{}, options)

    assert {:error, :authorization_unavailable} =
             UserAuthorization.authorize_delete([target], options)

    assert {:error, :authorization_unavailable} =
             UserAuthorization.authorize_target(target, options, "user:reset-password")
  end

  test "department commands preserve unavailable scope without broadening permissions" do
    subject =
      Principal.from_user(%{
        role_id: Identity.v7(),
        permissions: ["department:create", "department:update"]
      })

    target = Identity.v7()
    options = [authorization: %{principal: subject}]

    assert {:error, :authorization_unavailable} =
             DepartmentAuthorization.authorize_create(options, %{"parentId" => target})

    assert {:error, :authorization_unavailable} =
             DepartmentAuthorization.authorize_target(options, "department:update", target)

    assert {:error, :permission_denied} =
             DepartmentAuthorization.authorize_target(options, "department:delete", target)
  end

  test "command permission storage failures are not definite permission denials" do
    subject = Principal.from_user(%{role_id: Identity.v7()})
    options = [authorization: %{principal: subject}]

    assert Principal.roles_available?(subject)

    assert {:error, :authorization_unavailable} =
             UserAuthorization.authorize_create(%{}, options)
  end

  test "role assignment preserves a downstream target lookup failure" do
    assert :ok = Sandbox.checkout(Repo)

    role =
      %SysRole{}
      |> SysRole.changeset(%{
        role_key: "assignment_scope_#{System.unique_integer([:positive])}",
        role_name: "Assignment scope fixture",
        role_sort: 1,
        data_scope: "ALL",
        status: 1
      })
      |> Repo.insert!()

    subject = Principal.from_user(%{role_id: role.role_id, permissions: ["role:assign"]})
    options = [authorization: %{principal: subject}]
    target = Identity.v7()

    # The normal missing-target decision is delegated to the domain command.
    assert :ok = RoleAuthorization.authorize_assignment(options, "role:assign", [target])

    owner = self()
    ref = make_ref()
    handler = {__MODULE__, ref}
    event = Repo.config()[:telemetry_prefix] ++ [:query]

    assert :ok =
             :telemetry.attach(
               handler,
               event,
               &__MODULE__.release_after_resource_scope/4,
               {owner, ref}
             )

    try do
      assert {:error, :authorization_unavailable} =
               RoleAuthorization.authorize_assignment(options, "role:assign", [target])

      assert_receive {^ref, :connection_released, :ok}
      assert_receive {^ref, :target_read_failed}
    after
      :telemetry.detach(handler)
    end
  end

  test "invalid user targets retain explicit denial" do
    subject = Principal.from_user(%{permissions: ["user:update"]})
    options = [authorization: %{principal: subject}]

    assert {:error, :data_scope_denied} =
             UserAuthorization.authorize_update("invalid", %{}, options)
  end

  @doc false
  def release_after_resource_scope(_event, _measurements, metadata, {owner, ref}) do
    if self() == owner and metadata.repo == Repo do
      case {metadata.source, metadata.result} do
        {"sys_role", {:ok, _rows}} ->
          send(owner, {ref, :connection_released, Sandbox.checkin(Repo)})

        {"sys_user", {:error, error}}
        when is_struct(error, DBConnection.OwnershipError) or
               is_struct(error, DBConnection.ConnectionError) ->
          send(owner, {ref, :target_read_failed})

        _ ->
          :ok
      end
    end
  end
end
