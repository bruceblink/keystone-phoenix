defmodule KeystonePhoenix.PermissionTest do
  use KeystonePhoenix.DataCase, async: false

  alias KeystonePhoenix.Department
  alias KeystonePhoenix.Department.SysDept
  alias KeystonePhoenix.Authz.{SysPermission, SysRolePermission}
  alias KeystonePhoenix.Authz
  alias KeystonePhoenix.Identity
  alias KeystonePhoenix.Menu.SysMenu
  alias KeystonePhoenix.Permission
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role
  alias KeystonePhoenix.Role.{SysRole, SysRoleMenu}
  alias KeystonePhoenix.User.SysUser
  alias KeystonePhoenix.User.SysUserRole

  test "checks exact role menu permissions without an admin bypass" do
    role = insert_role(%{role_key: unique("permission_role")})

    menu =
      %SysMenu{}
      |> SysMenu.changeset(%{
        menu_name: "用户列表",
        menu_type: 0,
        parent_id: nil,
        permission: "user:read",
        status: 1
      })
      |> Repo.insert!()

    Repo.insert!(%SysRoleMenu{role_id: role.role_id, menu_id: menu.menu_id})
    insert_permission(role.role_id, "user:read")
    user = %{user_id: Identity.v7(), role_id: role.role_id}

    assert Permission.allowed?(user, "user:read")
    refute Permission.allowed?(user, "user:delete")
    refute Permission.allowed?(%{}, "user:update")
  end

  test "unions API permissions across persisted user roles" do
    first_role = insert_role(%{role_key: unique("union_first")})
    second_role = insert_role(%{role_key: unique("union_second")})
    insert_permission(first_role.role_id, "user:read")
    insert_permission(second_role.role_id, "role:read")

    user =
      %SysUser{}
      |> SysUser.create_changeset(%{
        username: unique("union_user"),
        password: "Strong!123",
        role_id: first_role.role_id,
        status: 1
      })
      |> Repo.insert!()

    user_id = user.user_id

    Repo.insert_all(SysUserRole, [
      %{user_id: user_id, role_id: first_role.role_id},
      %{user_id: user_id, role_id: second_role.role_id}
    ])

    principal = %{user_id: user_id, role_id: first_role.role_id}
    assert Authz.allowed?(principal, "user:read")
    assert Authz.allowed?(principal, "role:read")
    assert Permission.allowed?(principal, "role:read")

    Repo.delete_all(
      from membership in SysUserRole,
        where: membership.user_id == ^user_id and membership.role_id == ^second_role.role_id
    )

    refute Authz.allowed?(principal, "role:read")
    assert Authz.allowed?(principal, "user:read")
  end

  test "enforces custom and department-tree data scopes" do
    parent = insert_dept(100, nil, "")
    child = insert_dept(101, parent.dept_id, to_string(parent.dept_id))
    other = insert_dept(102, nil, "")
    role = insert_role(%{data_scope: "DEPARTMENT_AND_CHILDREN", role_key: unique("tree_role")})
    user = %{user_id: Identity.v7(), role_id: role.role_id, dept_id: parent.dept_id}

    assert Permission.data_scope_allowed?(user, :dept, child.dept_id)
    refute Permission.data_scope_allowed?(user, :dept, other.dept_id)

    {:ok, custom_role} =
      role
      |> SysRole.changeset(%{data_scope: "CUSTOM", dept_id_set: other.dept_id})
      |> Repo.update()

    custom_user = %{user | role_id: custom_role.role_id}
    assert Permission.data_scope_allowed?(custom_user, :dept, other.dept_id)
    refute Permission.data_scope_allowed?(custom_user, :dept, child.dept_id)
    refute Permission.data_scope_allowed?(custom_user, :dept, nil)
  end

  test "unions data scopes across persisted user roles" do
    parent = insert_dept(106, nil, "")
    other = insert_dept(107, nil, "")
    outside = insert_dept(108, nil, "")

    department_role =
      insert_role(%{
        data_scope: "DEPARTMENT",
        role_key: unique("union_department_scope")
      })

    custom_role =
      insert_role(%{
        data_scope: "CUSTOM",
        dept_id_set: to_string(other.dept_id),
        role_key: unique("union_custom_scope")
      })

    actor = insert_scope_user(parent.dept_id, department_role.role_id)
    parent_user = insert_scope_user(parent.dept_id, nil)
    other_user = insert_scope_user(other.dept_id, nil)
    outside_user = insert_scope_user(outside.dept_id, nil)

    Repo.insert_all(SysUserRole, [
      %{user_id: actor.user_id, role_id: department_role.role_id},
      %{user_id: actor.user_id, role_id: custom_role.role_id}
    ])

    scoped_user_ids =
      from(user in SysUser, where: user.deleted == false, select: user.user_id)
      |> Permission.scope_users(actor)
      |> Repo.all()
      |> MapSet.new()

    assert parent_user.user_id in scoped_user_ids
    assert other_user.user_id in scoped_user_ids
    refute outside_user.user_id in scoped_user_ids

    scoped_department_ids =
      from(dept in SysDept, where: dept.deleted == false, select: dept.dept_id)
      |> Permission.scope_departments(actor)
      |> Repo.all()
      |> MapSet.new()

    assert parent.dept_id in scoped_department_ids
    assert other.dept_id in scoped_department_ids
    refute outside.dept_id in scoped_department_ids
    assert Permission.data_scope_allowed?(actor, :dept, parent.dept_id)
    assert Permission.data_scope_allowed?(actor, :dept, other.dept_id)
    refute Permission.data_scope_allowed?(actor, :dept, outside.dept_id)
    assert Permission.user_update_allowed?(actor, other_user.user_id, %{})
    refute Permission.user_update_allowed?(actor, outside_user.user_id, %{})

    # 结构化范围决策与既有布尔接口保持同一正常读取语义。
    assert :ok = Authz.authorize_scope(actor, :dept, parent.dept_id)
    assert {:error, :data_scope_denied} = Authz.authorize_scope(actor, :dept, outside.dept_id)
    assert :ok = Authz.authorize_scope(actor, :users, [parent_user.user_id, other_user.user_id])

    assert {:error, :data_scope_denied} =
             Authz.authorize_scope(actor, :users, [parent_user.user_id, outside_user.user_id])

    assert :ok =
             Authz.authorize_scope(actor, :user_update, other_user.user_id, %{attrs: %{}})

    assert {:error, :data_scope_denied} =
             Authz.authorize_scope(actor, :user_update, outside_user.user_id, %{attrs: %{}})

    Repo.delete_all(
      from membership in SysUserRole,
        where: membership.user_id == ^actor.user_id and membership.role_id == ^custom_role.role_id
    )

    narrowed_ids =
      from(user in SysUser, where: user.deleted == false, select: user.user_id)
      |> Permission.scope_users(actor)
      |> Repo.all()
      |> MapSet.new()

    refute other_user.user_id in narrowed_ids
    assert parent_user.user_id in narrowed_ids

    Repo.insert!(%SysUserRole{user_id: actor.user_id, role_id: custom_role.role_id})

    Repo.update!(
      Ecto.Changeset.change(Repo.get!(SysRole, custom_role.role_id), data_scope: "ALL")
    )

    global_ids =
      from(user in SysUser, where: user.deleted == false, select: user.user_id)
      |> Permission.scope_users(actor)
      |> Repo.all()
      |> MapSet.new()

    assert outside_user.user_id in global_ids
  end

  test "applies department scope to direct detail queries" do
    parent = insert_dept(103, nil, "")
    child = insert_dept(104, parent.dept_id, to_string(parent.dept_id))
    other = insert_dept(105, nil, "")
    role = insert_role(%{data_scope: "DEPARTMENT_AND_CHILDREN", role_key: unique("detail_scope")})

    actor = %{user_id: Identity.v7(), role_id: role.role_id, dept_id: parent.dept_id}

    assert {:ok, _} = Department.get_dept(parent.dept_id, actor)
    assert {:ok, _} = Department.get_dept(child.dept_id, actor)
    assert {:error, :not_found} = Department.get_dept(other.dept_id, actor)
  end

  test "accepts comma separated menu IDs from LiveView forms" do
    role = insert_role(%{role_key: unique("form_role")})
    manager_role = insert_role(%{data_scope: "ALL", role_key: unique("form_manager")})

    menu =
      %SysMenu{}
      |> SysMenu.changeset(%{
        menu_name: "角色菜单",
        menu_type: 0,
        parent_id: nil,
        permission: "role:read",
        status: 1
      })
      |> Repo.insert!()

    assert {:ok, _updated} =
             KeystonePhoenix.Role.update_role(
               role.role_id,
               %{
                 "roleName" => role.role_name,
                 "roleKey" => role.role_key,
                 "roleSort" => role.role_sort,
                 "dataScope" => role.data_scope,
                 "status" => role.status,
                 "menuIds" => menu.menu_id
               },
               authorization: %{
                 principal: %{
                   user_id: Identity.v7(),
                   role_id: manager_role.role_id,
                   permissions: ["role:update", "permission:manage"]
                 },
                 permission: "role:update"
               }
             )

    assert Role.menu_ids_for_role(role.role_id) == [menu.menu_id]
  end

  test "protects role permission metadata behind an explicit permission" do
    role = insert_role(%{role_key: unique("metadata_role")})
    user = %{user_id: Identity.v7(), role_id: role.role_id}

    refute Permission.role_metadata_allowed?(user, %{"menuIds" => "1"})
    refute Permission.role_metadata_allowed?(user, %{"dataScope" => "ALL"})
    assert Permission.role_metadata_allowed?(user, %{"roleName" => "普通编辑"})

    permission_menu =
      %SysMenu{}
      |> SysMenu.changeset(%{
        menu_name: "角色权限配置",
        menu_type: 0,
        parent_id: nil,
        permission: "role:manage",
        status: 1
      })
      |> Repo.insert!()

    Repo.insert!(%SysRoleMenu{role_id: role.role_id, menu_id: permission_menu.menu_id})
    insert_permission(role.role_id, "role:manage")
    assert Permission.role_metadata_allowed?(user, %{"menuIds" => "1"})
  end

  test "protects menu permission metadata behind an explicit permission" do
    role = insert_role(%{role_key: unique("menu_metadata_role")})
    user = %{user_id: Identity.v7(), role_id: role.role_id}

    refute Permission.menu_metadata_allowed?(user, %{"permission" => "user:read"})
    assert Permission.menu_metadata_allowed?(user, %{"menuName" => "普通菜单"})
  end

  defp insert_role(attrs) do
    attrs =
      Map.merge(
        %{
          role_name: "权限角色",
          role_key: unique("role"),
          role_sort: 1,
          data_scope: "ALL",
          dept_id_set: "",
          status: 1
        },
        attrs
      )

    %SysRole{}
    |> SysRole.changeset(attrs)
    |> Repo.insert!()
  end

  defp insert_dept(legacy_id, parent_id, ancestors) do
    ancestors = if parent_id, do: to_string(parent_id), else: ancestors

    %SysDept{}
    |> SysDept.changeset(%{
      parent_id: parent_id,
      ancestors: ancestors,
      dept_name: "部门 #{legacy_id}",
      status: 1
    })
    |> Repo.insert!()
  end

  defp insert_scope_user(dept_id, role_id) do
    attrs = %{
      username: unique("scope_union_user"),
      password: "Strong!123",
      dept_id: dept_id,
      role_id: role_id,
      status: 1
    }

    %SysUser{}
    |> SysUser.create_changeset(attrs)
    |> Repo.insert!()
  end

  defp unique(prefix), do: "#{prefix}_#{System.unique_integer([:positive])}"

  defp insert_permission(role_id, permission) do
    entry =
      Repo.get_by(SysPermission, permission: permission) ||
        Repo.insert!(%SysPermission{
          permission_id: Identity.permission_id(permission),
          permission: permission,
          resource: permission |> String.split(":") |> Enum.at(0),
          domain: "default",
          action: permission |> String.split(":") |> List.last(),
          status: 1,
          deprecated: false
        })

    Repo.insert!(%SysRolePermission{role_id: role_id, permission_id: entry.permission_id})
  end
end
