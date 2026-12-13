defmodule KeystonePhoenix.Authz.RoleResolutionUnavailableTest do
  # Deliberately no DataCase checkout: the repository is in manual sandbox mode.
  # This exercises an actual DBConnection ownership failure without changing schema or privileges.
  use ExUnit.Case, async: true

  alias KeystonePhoenix.{Authz, Permission}
  alias KeystonePhoenix.Authz.{Command, PolicyStore, Principal, ResourceScope}
  alias KeystonePhoenix.User.RoleResolution

  test "unavailable association lookup cannot fall back to legacy roles or snapshots" do
    actor = %{
      user_id: KeystonePhoenix.Identity.v7(),
      role_id: KeystonePhoenix.Identity.v7(),
      permissions: ["user:read", "permission:manage"],
      data_scope: "ALL"
    }

    assert {:error, :authorization_unavailable} = RoleResolution.resolve(actor)
    subject = Principal.from_user(actor)
    assert subject.roles == []
    refute Principal.roles_available?(subject)

    for candidate <- [actor, subject] do
      refute Authz.allowed?(candidate, "user:read")
      refute Principal.admin?(candidate)
      refute Permission.admin?(candidate)
      assert {:error, :authorization_unavailable} = Authz.authorize(candidate, "user:read")

      assert {:error, :authorization_unavailable} =
               PolicyStore.allowed_decision?(candidate, "user:read")

      assert {:error, :authorization_unavailable} =
               Permission.allowed_decision?(candidate, "user:read")

      assert {:error, :authorization_unavailable} = ResourceScope.authorize(candidate, :role, %{})
      assert {:error, :authorization_unavailable} = ResourceScope.owner_scope(candidate, :notice)

      assert {:error, :authorization_unavailable} =
               Command.authorize_resource(
                 [authorization: %{principal: candidate}],
                 "user:read",
                 :role
               )
    end
  end
end
