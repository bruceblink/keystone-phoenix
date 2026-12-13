defmodule KeystonePhoenix.Authz.RoleMetadataStorageTest do
  use ExUnit.Case, async: true

  alias KeystonePhoenix.{Authz, Identity}
  alias KeystonePhoenix.Authz.{PolicyStore, Principal}
  alias KeystonePhoenix.Role.Authorization, as: RoleAuthorization

  test "resolved role with unavailable storage distinguishes protected metadata from ordinary edits" do
    subject = Principal.from_user(%{role_id: Identity.v7()})
    assert Principal.roles_available?(subject)

    for attrs <- [%{"permissions" => []}, %{"menuIds" => []}, %{data_scope: "ALL"}] do
      assert {:error, :authorization_unavailable} =
               PolicyStore.role_metadata_decision(subject, attrs)

      assert {:error, :authorization_unavailable} =
               Authz.authorize_role_metadata(subject, attrs)

      refute Authz.role_metadata_allowed?(subject, attrs)
    end

    assert :ok = Authz.authorize_role_metadata(subject, %{"roleName" => "ordinary edit"})
  end

  test "failed role resolution is unavailable even with a permission snapshot" do
    subject = %Principal{
      role_lookup: {:error, :authorization_unavailable},
      permissions: ["permission:manage"]
    }

    assert {:error, :authorization_unavailable} =
             Authz.authorize_role_metadata(subject, %{"permissions" => []})

    assert {:error, :authorization_unavailable} =
             Authz.authorize_role_metadata(subject, %{"roleName" => "ordinary edit"})
  end

  test "human administrator and exact delegation remain distinct from API key administration" do
    attrs = %{"permissions" => []}
    assert :ok = Authz.authorize_role_metadata(%{permissions: ["permission:manage"]}, attrs)
    assert :ok = Authz.authorize_role_metadata(%{permissions: ["role:manage"]}, attrs)

    assert {:error, :permission_denied} =
             Authz.authorize_role_metadata(%{permissions: ["role:update"]}, attrs)

    assert {:error, :permission_denied} =
             Authz.authorize_role_metadata(
               %{credential_type: "API_KEY", permissions: ["permission:manage"]},
               attrs
             )
  end

  test "role commands retain a metadata failure after permission and resource scope allow" do
    subject =
      Principal.from_user(%{
        "permissions" => ["role:update"],
        "dataScope" => "ALL",
        role_id: Identity.v7()
      })

    assert Principal.roles_available?(subject)

    options = [authorization: %{principal: subject}]

    assert :ok =
             RoleAuthorization.authorize_write(options, "role:update", %{"roleName" => "edit"})

    assert {:error, :authorization_unavailable} =
             RoleAuthorization.authorize_write(options, "role:update", %{"permissions" => []})

    assert {:error, :permission_denied} =
             RoleAuthorization.authorize_write(options, "role:delete", %{})
  end

  test "a known delegated allowance is sufficient despite an unavailable alternative" do
    subject = Principal.from_user(%{"permissions" => ["role:manage"], role_id: Identity.v7()})
    assert :ok = Authz.authorize_role_metadata(subject, %{"dataScope" => "ALL"})
  end
end
