defmodule KeystonePhoenix.RoleMemberProjectionTest do
  use KeystonePhoenix.DataCase, async: false

  import KeystonePhoenixWeb.LiveAuthenticationTestSupport

  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role
  alias KeystonePhoenix.User.SysUserRole

  test "full role member projections restrict audit actor names to the member query scope" do
    {actor, role} = create_scoped_user()
    Repo.update!(Ecto.Changeset.change(role, data_scope: "DEPARTMENT"))

    {_inside, outside} = insert_test_departments()
    {:ok, foreign} = create_user(%{"dept_id" => outside.dept_id})

    {:ok, allocated} =
      create_user(%{"dept_id" => actor.dept_id, "username" => unique("assigned_member")})

    {:ok, unallocated} =
      create_user(%{"dept_id" => actor.dept_id, "username" => unique("candidate_member")})

    for user <- [allocated, unallocated] do
      Repo.update!(
        Ecto.Changeset.change(user, creator_id: actor.user_id, updater_id: foreign.user_id)
      )
    end

    Repo.insert!(%SysUserRole{user_id: allocated.user_id, role_id: role.role_id})

    for {user, fetch} <- [
          {allocated, &Role.list_allocated_users/3},
          {unallocated, &Role.list_unallocated_users/3}
        ] do
      params = %{"username" => user.username, "pageSize" => 20}

      assert %{rows: [row], total: 1} = fetch.(role.role_id, params, actor)
      assert row["userId"] == user.user_id
      assert row["creatorName"] == actor.username
      assert row["updaterName"] == ""
      assert row["updaterId"] == foreign.user_id

      assert %{rows: [identity], total: 1} =
               fetch.(role.role_id, Map.put(params, "include", "identity"), actor)

      assert identity == %{id: user.user_id, username: user.username, displayName: user.nickname}
    end
  end
end
