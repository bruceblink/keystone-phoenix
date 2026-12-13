defmodule KeystonePhoenix.RoleMembershipConcurrencyTest do
  use ExUnit.Case, async: false

  import Ecto.Query
  import KeystonePhoenix.AdminScopeTestSupport, only: [all_scope_principal: 1]

  alias Ecto.Adapters.SQL.Sandbox
  alias KeystonePhoenix.{Repo, Role}
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.User.{RoleMembership, SysUser, SysUserRole}

  test "a waiting bulk revocation observes the administrator membership committed under the row lock" do
    {user, admin_role} =
      unboxed(fn ->
        user =
          %SysUser{}
          |> SysUser.create_changeset(%{
            username: "role_revoke_race_#{System.unique_integer([:positive])}",
            password: "Strong!123",
            status: 1
          })
          |> Repo.insert!()

        {user, Repo.get_by!(SysRole, role_key: "admin", deleted: false)}
      end)

    on_exit(fn ->
      unboxed(fn ->
        Repo.delete_all(from(m in SysUserRole, where: m.user_id == ^user.user_id))
        Repo.delete_all(from(u in SysUser, where: u.user_id == ^user.user_id))
      end)
    end)

    parent = self()
    ready_ref = make_ref()

    grant =
      Task.async(fn ->
        unboxed(fn ->
          Repo.transaction(fn ->
            result = Role.assign_users(admin_role.role_id, [user.user_id], options())
            send(parent, {ready_ref, result})

            receive do
              :commit -> :ok
            after
              15_000 -> Repo.rollback(:grant_timeout)
            end
          end)
        end)
      end)

    try do
      assert_receive {^ready_ref, :ok}, 5_000

      revoke =
        Task.async(fn ->
          unboxed(fn -> Role.unassign_users([user.user_id], options()) end)
        end)

      try do
        assert :ok = await_user_row_waiter(System.monotonic_time(:millisecond) + 5_000)
        send(grant.pid, :commit)

        assert {:ok, :ok} = Task.await(grant, 10_000)
        assert {:error, :protected_admin_membership} = Task.await(revoke, 10_000)

        unboxed(fn ->
          saved = Repo.get!(SysUser, user.user_id)
          assert saved.role_id == admin_role.role_id
          assert saved.permission_version == user.permission_version + 1
          assert RoleMembership.list_role_ids_for_user(user.user_id) == [admin_role.role_id]
        end)
      after
        if Process.alive?(revoke.pid), do: Task.shutdown(revoke, :brutal_kill)
      end
    after
      if Process.alive?(grant.pid), do: Task.shutdown(grant, :brutal_kill)
    end
  end

  defp options do
    [authorization: %{principal: all_scope_principal(%{permissions: ["role:assign"]})}]
  end

  defp await_user_row_waiter(deadline) do
    count =
      unboxed(fn ->
        Repo.query!("""
        SELECT count(*)
        FROM pg_stat_activity
        WHERE datname = current_database()
          AND pid <> pg_backend_pid()
          AND query ILIKE '%sys_user%'
          AND query ILIKE '%FOR UPDATE%'
          AND wait_event_type = 'Lock'
        """).rows
      end)
      |> hd()
      |> hd()

    cond do
      count > 0 ->
        :ok

      System.monotonic_time(:millisecond) < deadline ->
        Process.sleep(10)
        await_user_row_waiter(deadline)

      true ->
        {:error, :user_row_waiter_not_observed}
    end
  end

  defp unboxed(fun), do: Sandbox.unboxed_run(Repo, fun)
end
