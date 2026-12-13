defmodule KeystonePhoenix.Authz.MenuMetadataStorageTest do
  use ExUnit.Case, async: true

  alias KeystonePhoenix.{Authz, Identity, Menu}
  alias KeystonePhoenix.Authz.{PolicyStore, Principal}

  test "resolved role with unavailable policy storage retains the metadata error" do
    subject = Principal.from_user(%{role_id: Identity.v7()})
    assert Principal.roles_available?(subject)

    for attrs <- [
          %{"permission" => nil},
          %{"permissionKey" => "user:read"},
          %{permission: "user:read"},
          %{permission_key: "user:read"}
        ] do
      assert {:error, :authorization_unavailable} =
               PolicyStore.menu_metadata_decision(subject, attrs)

      assert {:error, :authorization_unavailable} = Authz.authorize_menu_metadata(subject, attrs)
      refute Authz.menu_metadata_allowed?(subject, attrs)
    end

    assert :ok = Authz.authorize_menu_metadata(subject, %{"menuName" => "ordinary edit"})
  end

  test "role resolution failure cannot be bypassed by a permission snapshot" do
    subject = %Principal{
      role_lookup: {:error, :authorization_unavailable},
      permissions: ["permission:manage", "menu:manage"]
    }

    assert {:error, :authorization_unavailable} =
             Authz.authorize_menu_metadata(subject, %{"permission" => "user:read"})

    assert {:error, :authorization_unavailable} =
             Authz.authorize_menu_metadata(subject, %{"menuName" => "ordinary edit"})
  end

  test "human administration and delegated management preserve API key boundaries" do
    attrs = %{"permission" => "user:read"}
    assert :ok = Authz.authorize_menu_metadata(%{permissions: ["permission:manage"]}, attrs)
    assert :ok = Authz.authorize_menu_metadata(%{permissions: ["menu:manage"]}, attrs)

    assert {:error, :permission_denied} =
             Authz.authorize_menu_metadata(%{permissions: ["menu:update"]}, attrs)

    assert {:error, :permission_denied} =
             Authz.authorize_menu_metadata(
               %{credential_type: "API_KEY", permissions: ["permission:manage"]},
               attrs
             )

    assert :ok =
             Authz.authorize_menu_metadata(
               %{credential_type: "API_KEY", permissions: ["menu:manage"]},
               attrs
             )
  end

  test "known delegated allowance survives an unavailable alternative" do
    subject = Principal.from_user(%{"permissions" => ["menu:manage"], role_id: Identity.v7()})
    assert :ok = Authz.authorize_menu_metadata(subject, %{"permission" => nil})
  end

  test "domain writes retain unavailable metadata after command and scope checks pass" do
    subject =
      Principal.from_user(%{
        "permissions" => ["menu:create", "menu:update"],
        "dataScope" => "ALL",
        role_id: Identity.v7()
      })

    assert Principal.roles_available?(subject)
    options = [authorization: %{principal: subject}]

    assert {:error, :authorization_unavailable} =
             Menu.create_menu(%{"permission" => "user:read"}, options)

    assert {:error, :authorization_unavailable} =
             Menu.update_menu(Identity.v7(), %{permission: nil}, options)

    assert {:error, :data_scope_denied} =
             Menu.create_menu(%{"permission" => "user:read"},
               authorization: %{
                 principal: %{
                   permissions: ["menu:create", "menu:manage"],
                   data_scope: "DEPARTMENT"
                 }
               }
             )
  end
end

defmodule KeystonePhoenix.Authz.MenuMetadataWriteTest do
  use KeystonePhoenix.DataCase, async: false

  alias KeystonePhoenix.Menu
  alias KeystonePhoenix.Menu.SysMenu

  test "domain creation and updates enforce binding permission without changing existing bindings" do
    basic = authorization(["menu:create", "menu:update"])
    managed = authorization(["menu:create", "menu:update", "menu:manage"])
    attrs = %{"menuName" => "metadata_#{System.unique_integer([:positive])}", "menuType" => 1}

    count = Repo.aggregate(SysMenu, :count)

    assert {:error, :permission_denied} =
             Menu.create_menu(Map.put(attrs, "permission", "user:read"), basic)

    assert Repo.aggregate(SysMenu, :count) == count

    assert {:ok, menu} = Menu.create_menu(Map.put(attrs, "permission", "user:read"), managed)

    for change <- [
          %{"permission" => nil},
          %{permission: "role:read"},
          %{"permissionKey" => "role:read"},
          %{permission_key: "role:read"}
        ] do
      assert {:error, :permission_denied} = Menu.update_menu(menu.menu_id, change, basic)
    end

    assert Menu.menu_to_map(Repo.get!(SysMenu, menu.menu_id))["permission"] == "user:read"

    assert {:ok, edited} = Menu.update_menu(menu.menu_id, %{"menuName" => "ordinary edit"}, basic)
    assert edited.menu_name == "ordinary edit"
    assert Menu.menu_to_map(edited)["permission"] == "user:read"

    assert {:ok, cleared} = Menu.update_menu(menu.menu_id, %{"permission" => nil}, managed)
    assert Menu.menu_to_map(cleared)["permission"] == nil

    assert {:ok, _ordinary} =
             Menu.create_menu(%{"menuName" => "ordinary creation", "menuType" => 1}, basic)
  end

  defp authorization(permissions),
    do: [authorization: %{principal: %{permissions: permissions, data_scope: "ALL"}}]
end
