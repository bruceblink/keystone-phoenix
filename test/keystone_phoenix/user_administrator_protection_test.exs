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

  test "a session revocation database failure rolls back the entire deletion batch" do
    [first, second] = Enum.sort_by([insert_user(nil), insert_user(nil)], & &1.user_id)
    {:ok, first_tokens} = Auth.login_plaintext(first.username, "Strong!123")
    {:ok, second_tokens} = Auth.login_plaintext(second.username, "Strong!123")

    # 仅第二个用户的撤销失败；第一个用户及其会话也必须回滚。
    reject_session_revoke(second.user_id)

    assert {:error, :unavailable} =
             User.delete_users([first.user_id, second.user_id], delete_options())

    for user <- [first, second] do
      refute Repo.get!(SysUser, user.user_id).deleted
    end

    assert {:ok, _context} = Auth.session_context(first_tokens.token)
    assert {:ok, _context} = Auth.session_context(second_tokens.token)
  end

  test "disabling an account rolls back user status when session revocation fails" do
    user = insert_user(nil)
    {:ok, tokens} = Auth.login_plaintext(user.username, "Strong!123")
    before = Repo.get!(SysUser, user.user_id)
    reject_session_revoke(user.user_id)

    options = [authorization: %{principal: all_scope_principal(%{permissions: ["user:update"]})}]

    assert {:error, :unavailable} = User.change_status(user.user_id, 0, options)
    assert Repo.get!(SysUser, user.user_id) == before
    assert {:ok, _context} = Auth.session_context(tokens.token)
  end

  defp reject_session_revoke(user_id) do
    Repo.query!("""
    CREATE FUNCTION reject_batch_session_revoke() RETURNS trigger
    LANGUAGE plpgsql AS $guard$
    BEGIN
      IF OLD.user_id = '#{user_id}'::uuid AND NEW.active = false THEN
        RAISE EXCEPTION 'injected batch session revocation failure';
      END IF;
      RETURN NEW;
    END;
    $guard$
    """)

    Repo.query!("""
    CREATE TRIGGER reject_batch_session_revoke
    BEFORE UPDATE ON auth_sessions
    FOR EACH ROW EXECUTE FUNCTION reject_batch_session_revoke()
    """)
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
