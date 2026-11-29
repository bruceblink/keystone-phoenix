defmodule KeystonePhoenixWeb.ForgeLabControllerTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  alias KeystonePhoenix.Auth
  alias KeystonePhoenix.Authz.{SysPermission, SysRolePermission}
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.User.{RoleMembership, SysUser}

  @tag :integration
  test "returns a free ForgeLab access result for a logged-in user" do
    role = create_role(["forgelab:read", "forgelab:run"])
    user = create_user(role)

    response = access(login(user))
    data = json_response(response, 200)["data"]

    assert data["authenticated"]
    assert data["provider"] == "keystone"
    assert data["userId"] == user.user_id
    assert data["username"] == user.username
    assert data["plan"] == "free"
    assert data["entitlements"] == ["read", "run"]

    assert data["capabilities"] == %{
             "admin" => false,
             "premium" => false,
             "read" => true,
             "run" => true
           }
  end

  @tag :integration
  test "computes paid and administrator capabilities from current permissions" do
    paid_role = create_role(["forgelab:premium", "forgelab:read", "forgelab:run"])
    admin_role = create_role(["permission:manage"])
    user = create_user([paid_role, admin_role])

    data = json_response(access(login(user)), 200)["data"]

    assert data["plan"] == "pro"
    assert data["entitlements"] == ["premium", "pro", "read", "run"]
    assert data["capabilities"]["premium"]
    assert data["capabilities"]["admin"]
  end

  @tag :integration
  test "requires a human Keystone access token" do
    anonymous = get(build_conn(), "/api/v1/forgelab/access")

    assert anonymous.status == 401
    assert get_in(json_response(anonymous, 401), ["error", "code"]) == "session_revoked"
    assert Plug.Conn.get_resp_header(anonymous, "cache-control") == ["no-store"]
  end

  defp create_role(permissions) when is_list(permissions) do
    role =
      %SysRole{}
      |> SysRole.changeset(%{
        role_name: "ForgeLab 验收角色 #{System.unique_integer([:positive])}",
        role_key: "forgelab_test_#{System.unique_integer([:positive])}",
        role_sort: 1,
        data_scope: "SELF",
        status: 1
      })
      |> Repo.insert!()

    Enum.each(permissions, fn permission ->
      entry = Repo.get_by!(SysPermission, permission: permission)

      Repo.insert!(%SysRolePermission{
        role_id: role.role_id,
        permission_id: entry.permission_id
      })
    end)

    role
  end

  defp create_user(%SysRole{} = role), do: create_user([role])

  defp create_user(roles) do
    role = List.first(roles)

    user =
      %SysUser{}
      |> SysUser.create_changeset(%{
        role_id: role.role_id,
        username: "forgelab_#{System.unique_integer([:positive])}",
        password: "Strong!123",
        status: 1
      })
      |> Repo.insert!()

    RoleMembership.replace_user_roles(
      Enum.map([user], & &1.user_id),
      Enum.map(roles, & &1.role_id)
    )

    user
  end

  defp login(user) do
    assert {:ok, tokens} = Auth.login_plaintext(user.username, "Strong!123", true)
    tokens.token
  end

  defp access(token) do
    build_conn()
    |> Plug.Conn.put_req_header("authorization", "Bearer #{token}")
    |> get("/api/v1/forgelab/access")
  end
end
