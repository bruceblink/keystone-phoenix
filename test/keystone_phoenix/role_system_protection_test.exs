defmodule KeystonePhoenix.RoleSystemProtectionTest do
  use KeystonePhoenix.DataCase, async: false

  import KeystonePhoenix.AdminScopeTestSupport, only: [all_scope_principal: 1]

  alias KeystonePhoenix.{Repo, Role, User}
  alias KeystonePhoenix.Role.{Permissions, SysRole, SystemRoleProtection}
  alias KeystonePhoenix.User.{RoleMembership, SysUser}

  test "system administrator identity and enabled status cannot be removed by ordinary commands" do
    admin = Repo.get_by!(SysRole, role_key: "admin", deleted: false)
    actor = options()
    user = create_member(admin.role_id)
    before_user = Repo.get!(SysUser, user.user_id)
    before_permissions = Permissions.list(admin.role_id)
    before_menus = Role.menu_ids_for_role(admin.role_id)

    for attrs <- [
          %{"roleKey" => "renamed_admin", "roleName" => "不应保存"},
          %{role_key: "renamed_admin"},
          %{"status" => 0},
          %{"status" => "0"},
          %{"roleKey" => "renamed_admin", "permissions" => [], "menuIds" => []}
        ] do
      assert {:error, :protected_role_metadata} = Role.update_role(admin.role_id, attrs, actor)
    end

    assert {:error, :protected_role_metadata} = Role.change_status(admin.role_id, 0, actor)

    assert {:error, :protected_role_metadata} =
             Role.update_data_scope(admin.role_id, %{"roleKey" => "renamed_admin"}, actor)

    assert Repo.get!(SysRole, admin.role_id) == admin
    assert Repo.get!(SysUser, user.user_id) == before_user
    assert Permissions.list(admin.role_id) == before_permissions
    assert Role.menu_ids_for_role(admin.role_id) == before_menus

    assert {:ok, updated} =
             Role.update_role(admin.role_id, %{"roleName" => "系统管理员"}, actor)

    assert updated.role_key == "admin"
    assert updated.status == 1
    assert updated.role_name == "系统管理员"
  end

  test "historically renamed administrator identity remains protected and can be restored" do
    admin = Repo.get!(SysRole, SystemRoleProtection.admin_id())
    user = create_member(admin.role_id)
    ordinary = create_role()
    principal = create_member(create_role().role_id)
    actor = options(principal)
    Repo.update!(Ecto.Changeset.change(admin, role_key: "legacy_admin_key", status: 0))

    assert RoleMembership.protected_admin?(Repo.get!(SysUser, user.user_id))
    assert {:error, :protected_role} = Role.delete_role(admin.role_id, actor)
    assert {:error, :protected_role} = Role.delete_roles([ordinary.role_id, admin.role_id], actor)
    refute Repo.get!(SysRole, ordinary.role_id).deleted

    assert {:error, :protected_admin_membership} = Role.unassign_users([user.user_id], actor)

    assert {:error, :protected_admin_membership} =
             User.update_user(user.user_id, %{"roleCodes" => []}, actor)

    assert {:error, :protected_role_metadata} =
             Role.update_role(admin.role_id, %{"roleKey" => "another_key"}, actor)

    assert {:error, :protected_role_metadata} =
             Role.update_role(ordinary.role_id, %{"roleKey" => "admin"}, actor)

    assert {:error, :protected_role_metadata} =
             Role.create_role(
               %{"roleKey" => "admin", "roleName" => "伪造管理员", "roleSort" => 1},
               actor
             )

    assert {:ok, restored} =
             Role.update_role(admin.role_id, %{"roleKey" => "admin", "status" => 1}, actor)

    assert restored.role_key == "admin"
    assert restored.status == 1
    assert RoleMembership.protected_admin?(Repo.get!(SysUser, user.user_id))
  end

  test "ordinary roles retain metadata and status updates without menu-manage permission" do
    role = create_role()
    actor = options()

    assert {:ok, updated} =
             Role.update_role(role.role_id, %{"roleKey" => "ordinary_renamed"}, actor)

    assert updated.role_key == "ordinary_renamed"

    status_actor = [
      authorization: %{principal: all_scope_principal(%{permissions: ["role:update"]})}
    ]

    assert {:ok, disabled} = Role.change_status(role.role_id, "0", status_actor)
    assert disabled.status == 0
    assert {:ok, enabled} = Role.change_status(role.role_id, 1, status_actor)
    assert enabled.status == 1
  end

  defp options(user \\ nil) do
    permissions = [
      "role:create",
      "role:update",
      "role:manage",
      "role:delete",
      "role:assign",
      "user:update"
    ]

    principal =
      if user do
        %{user_id: user.user_id, role_id: user.role_id, permissions: permissions}
      else
        all_scope_principal(%{permissions: permissions})
      end

    [authorization: %{principal: principal}]
  end

  defp create_role do
    %SysRole{}
    |> SysRole.changeset(%{
      role_name: "普通角色",
      role_key: "system_role_protection_#{System.unique_integer([:positive])}",
      role_sort: 1,
      data_scope: "ALL",
      status: 1
    })
    |> Repo.insert!()
  end

  defp create_member(role_id) do
    user =
      %SysUser{}
      |> SysUser.create_changeset(%{
        username: "system_role_member_#{System.unique_integer([:positive])}",
        password: "Strong!123",
        role_id: role_id,
        status: 1
      })
      |> Repo.insert!()

    RoleMembership.replace_user_roles([user.user_id], [role_id])
    user
  end
end
