defmodule KeystonePhoenix.UserAdministratorProtectionTest do
  use KeystonePhoenix.DataCase, async: false

  import KeystonePhoenix.AdminScopeTestSupport, only: [all_scope_principal: 1]

  alias KeystonePhoenix.{Auth, Repo, Role, User}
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

  test "explicit role replacement cannot remove primary, secondary or membership-only admin" do
    admin = Repo.get_by!(SysRole, role_key: "admin", deleted: false)
    ordinary = insert_role()
    legacy = insert_user(admin.role_id)
    secondary = insert_user(ordinary.role_id)
    member_only = insert_user(nil)
    RoleMembership.replace_user_roles([secondary.user_id], [ordinary.role_id, admin.role_id])
    RoleMembership.replace_user_roles([member_only.user_id], [admin.role_id])

    for user <- [legacy, secondary, member_only] do
      before = role_state(user)

      for attrs <- [
            %{"roleCodes" => [], "nickname" => "must not persist"},
            %{"roleCodes" => [ordinary.role_key]},
            %{"roleId" => nil},
            %{"roleId" => ordinary.role_id}
          ] do
        assert {:error, :protected_admin_membership} =
                 User.update_user(user.user_id, attrs, update_options())

        assert role_state(user) == before
      end

      assert {:ok, _user} =
               User.update_user(user.user_id, %{"roleCodes" => nil}, update_options())

      assert RoleMembership.protected_admin?(Repo.get!(SysUser, user.user_id))

      assert {:ok, _user} =
               User.update_user(
                 user.user_id,
                 %{"roleCodes" => [ordinary.role_key, admin.role_key]},
                 update_options()
               )

      assert RoleMembership.list_role_ids_for_user(user.user_id) ==
               Enum.sort([ordinary.role_id, admin.role_id])
    end
  end

  test "revocation validates the full batch before mutating any account or session" do
    admin = Repo.get_by!(SysRole, role_key: "admin", deleted: false)
    ordinary_role = insert_role()
    ordinary = insert_user(ordinary_role.role_id)
    legacy = insert_user(admin.role_id)
    secondary = insert_user(ordinary_role.role_id)
    member_only = insert_user(nil)
    RoleMembership.replace_user_roles([ordinary.user_id], [ordinary_role.role_id])
    RoleMembership.replace_user_roles([secondary.user_id], [ordinary_role.role_id, admin.role_id])
    RoleMembership.replace_user_roles([member_only.user_id], [admin.role_id])
    {:ok, tokens} = Auth.login_plaintext(ordinary.username, "Strong!123")

    for protected <- [legacy, secondary, member_only] do
      users = [ordinary, protected]
      before = Enum.map(users, &role_state/1)

      for batch <- [users, Enum.reverse(users)] do
        ids = Enum.map(batch, & &1.user_id)

        assert {:error, :protected_admin_membership} =
                 Role.unassign_users(admin.role_id, ids, assignment_options())

        assert {:error, :protected_admin_membership} =
                 Role.unassign_users(ids, assignment_options())

        assert Enum.map(users, &role_state/1) == before
        assert {:ok, _context} = Auth.session_context(tokens.token)
      end
    end

    # 普通角色仍可撤销，管理员的规范关联也允许调整其他角色。
    assert :ok =
             Role.unassign_users(ordinary_role.role_id, [secondary.user_id], assignment_options())

    assert RoleMembership.list_role_ids_for_user(secondary.user_id) == [admin.role_id]
    assert :ok = Role.unassign_users([ordinary.user_id], assignment_options())
    assert RoleMembership.list_role_ids_for_user(ordinary.user_id) == []
  end

  test "legacy-only administrator cannot be implicitly removed or silently materialized" do
    admin = Repo.get_by!(SysRole, role_key: "admin", deleted: false)
    ordinary_role = insert_role()
    legacy = insert_user(admin.role_id)
    ordinary = insert_user(nil)
    before = Enum.map([legacy, ordinary], &role_state/1)

    assert {:error, :protected_admin_membership} =
             Role.assign_users(
               ordinary_role.role_id,
               [ordinary.user_id, legacy.user_id],
               assignment_options()
             )

    assert Enum.map([legacy, ordinary], &role_state/1) == before

    # 没有关联的普通角色撤销是真正的空操作，不改写旧首选字段。
    assert :ok =
             Role.unassign_users(ordinary_role.role_id, [legacy.user_id], assignment_options())

    assert Enum.map([legacy, ordinary], &role_state/1) == before

    # 只有明确选择 admin 的授权命令才可以建立规范 admin 关联。
    assert :ok = Role.assign_users(admin.role_id, [legacy.user_id], assignment_options())

    assert :ok =
             Role.assign_users(ordinary_role.role_id, [legacy.user_id], assignment_options())

    assert RoleMembership.list_role_ids_for_user(legacy.user_id) ==
             Enum.sort([ordinary_role.role_id, admin.role_id])
  end

  test "disabled system administrator role remains protected during membership changes" do
    admin = Repo.get_by!(SysRole, role_key: "admin", deleted: false)
    ordinary_role = insert_role()
    actor = insert_user(ordinary_role.role_id)
    protected = insert_user(ordinary_role.role_id)
    RoleMembership.replace_user_roles([actor.user_id], [ordinary_role.role_id])
    RoleMembership.replace_user_roles([protected.user_id], [ordinary_role.role_id, admin.role_id])

    options = [
      authorization: %{
        principal: %{
          user_id: actor.user_id,
          role_id: ordinary_role.role_id,
          permissions: ["role:assign", "user:update"]
        }
      }
    ]

    Repo.update!(Ecto.Changeset.change(admin, status: 0))
    before = role_state(protected)

    assert {:error, :protected_admin_membership} =
             Role.unassign_users(admin.role_id, [protected.user_id], options)

    assert {:error, :protected_admin_membership} =
             User.update_user(protected.user_id, %{"roleCodes" => []}, options)

    assert role_state(protected) == before
  end

  defp role_state(user) do
    {Repo.get!(SysUser, user.user_id), RoleMembership.list_role_ids_for_user(user.user_id)}
  end

  defp update_options do
    [
      authorization: %{
        principal: all_scope_principal(%{permissions: ["user:update", "role:assign"]})
      }
    ]
  end

  defp assignment_options do
    [authorization: %{principal: all_scope_principal(%{permissions: ["role:assign"]})}]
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
