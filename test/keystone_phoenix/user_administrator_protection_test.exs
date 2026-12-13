defmodule KeystonePhoenix.UserAdministratorProtectionTest do
  use KeystonePhoenix.DataCase, async: false

  import KeystonePhoenix.AdminScopeTestSupport, only: [all_scope_principal: 1]

  alias KeystonePhoenix.{Auth, Repo, User}
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.User.{RoleMembership, SysUser}

  test "administrator deletion protection covers primary, secondary and membership-only roles" do
    admin = Repo.get_by!(SysRole, role_key: "admin", deleted: false)
    ordinary_role = insert_role()
    legacy = insert_user(admin.role_id)
    secondary = insert_user(ordinary_role.role_id)
    member_only = insert_user(nil)
    RoleMembership.replace_user_roles([secondary.user_id], [ordinary_role.role_id, admin.role_id])
    RoleMembership.replace_user_roles([member_only.user_id], [admin.role_id])

    for user <- [legacy, secondary, member_only] do
      assert RoleMembership.protected_admin?(user)
      assert {:error, :protected_user} = User.delete_users([user.user_id], delete_options())
      refute Repo.get!(SysUser, user.user_id).deleted
    end

    # 保持既有保护语义：停用 admin 角色不会解除管理员账号的删除保护。
    Repo.update!(Ecto.Changeset.change(admin, status: 0))
    assert RoleMembership.protected_admin?(secondary)
    assert RoleMembership.protected_admin?(legacy)
  end

  test "a mixed batch containing a secondary administrator preserves all users and sessions" do
    admin = Repo.get_by!(SysRole, role_key: "admin", deleted: false)
    ordinary_role = insert_role()
    ordinary = insert_user(ordinary_role.role_id)
    protected = insert_user(ordinary_role.role_id)
    RoleMembership.replace_user_roles([protected.user_id], [ordinary_role.role_id, admin.role_id])

    {:ok, tokens} = Auth.login_plaintext(ordinary.username, "Strong!123")
    ids = [ordinary.user_id, protected.user_id]

    for order <- [ids, Enum.reverse(ids)] do
      assert {:error, :protected_user} = User.delete_users(order, delete_options())
      refute Repo.get!(SysUser, ordinary.user_id).deleted
      refute Repo.get!(SysUser, protected.user_id).deleted
      assert {:ok, _context} = Auth.session_context(tokens.token)

      assert RoleMembership.list_role_ids_for_user(protected.user_id) ==
               Enum.sort([ordinary_role.role_id, admin.role_id])
    end

    assert :ok = User.delete_users([ordinary.user_id], delete_options())
    assert Repo.get!(SysUser, ordinary.user_id).deleted
    assert {:error, :invalid_token} = Auth.session_context(tokens.token)
    refute Repo.get!(SysUser, protected.user_id).deleted
  end

  defp insert_role do
    %SysRole{}
    |> SysRole.changeset(%{
      role_name: "普通角色",
      role_key: "delete_protection_#{System.unique_integer([:positive])}",
      role_sort: 1,
      data_scope: "ALL",
      status: 1
    })
    |> Repo.insert!()
  end

  defp insert_user(role_id) do
    %SysUser{}
    |> SysUser.create_changeset(%{
      username: "delete_guard_#{System.unique_integer([:positive])}",
      password: "Strong!123",
      role_id: role_id,
      status: 1
    })
    |> Repo.insert!()
  end

  defp delete_options do
    [authorization: %{principal: all_scope_principal(%{permissions: ["user:delete"]})}]
  end
end
