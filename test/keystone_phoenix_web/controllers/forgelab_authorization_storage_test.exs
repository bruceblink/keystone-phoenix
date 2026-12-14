defmodule KeystonePhoenixWeb.ForgeLabAuthorizationStorageTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  import Ecto.Query

  alias KeystonePhoenix.{Auth, Repo}
  alias KeystonePhoenix.Auth.Session
  alias KeystonePhoenix.Authz.{PolicyCache, SysPermission, SysRolePermission}
  alias KeystonePhoenix.ForgeLab.Access
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.User.SysUser
  alias KeystonePhoenixWeb.LiveViewSessionController

  @target_origin "https://lab.likanug.top"
  @password "Fixture-pass-123!"

  setup do
    previous = Application.get_env(:keystone_phoenix, :cors_allowed_origins)
    Application.put_env(:keystone_phoenix, :cors_allowed_origins, [@target_origin])

    on_exit(fn ->
      Application.put_env(:keystone_phoenix, :cors_allowed_origins, previous)
      PolicyCache.invalidate()
    end)

    :ok
  end

  test "successful roleless authorization is free and does not grant capabilities" do
    user = create_user(nil)
    assert {:ok, access} = Access.for_user(user)
    assert access["authenticated"]
    assert access["plan"] == "free"
    assert access["roles"] == []
    assert access["entitlements"] == []

    assert access["capabilities"] == %{
             "read" => false,
             "run" => false,
             "premium" => false,
             "admin" => false
           }

    assert {:ok, tokens} = Auth.login_plaintext(user.username, @password)
    assert json_response(access_request(tokens.token), 200)["data"] == access
  end

  test "administration follows the same live permission union, not cached policy" do
    role = create_role(["permission:manage", "forgelab:premium"])
    user = create_user(role.role_id)

    # Prime the old administrator decision before changing the policy fixture.
    assert KeystonePhoenix.Authz.admin?(user)
    assert {:ok, data} = Access.for_user(user)
    assert data["capabilities"]["admin"]
    assert data["plan"] == "pro"

    permission = Repo.get_by!(SysPermission, permission: "permission:manage")

    Repo.delete_all(
      from binding in SysRolePermission,
        where:
          binding.role_id == ^role.role_id and binding.permission_id == ^permission.permission_id
    )

    assert {:ok, updated} = Access.for_user(user)
    refute updated["capabilities"]["admin"]
    assert updated["capabilities"]["premium"]
    assert updated["plan"] == "pro"
  end

  test "API key credentials are rejected even with a role or supplied permissions" do
    user = create_user(nil)

    principal =
      Map.merge(Map.from_struct(user), %{
        credential_type: "API_KEY",
        permissions: ["forgelab:admin"]
      })

    assert {:error, :permission_denied} = Access.for_user(principal)
  end

  test "role membership storage failure is not an empty or downgraded access result" do
    user = create_user(nil)

    with_unavailable_relation("sys_user_role", fn ->
      assert {:error, :authorization_unavailable} = Access.for_user(user)
    end)

    assert {:ok, %{"roles" => []}} = Access.for_user(user)
  end

  test "REST preserves authorization storage failure after bearer authentication" do
    user = create_user(create_role(["forgelab:read", "permission:manage"]).role_id)
    assert {:ok, tokens} = Auth.login_plaintext(user.username, @password)
    assert {:ok, _} = Auth.authenticate_access_token(tokens.token)

    with_unavailable_relation("sys_role_permission", fn ->
      response = access_request(tokens.token)
      body = json_response(response, 503)
      assert body["success"] == false
      assert body["data"] == nil
      assert body["error"]["code"] == "authorization_unavailable"
      assert get_resp_header(response, "cache-control") == ["no-store"]
    end)

    assert {:ok, _} = Auth.authenticate_access_token(tokens.token)
    assert Session.active?(user.user_id, tokens.refresh_jti)
    assert json_response(access_request(tokens.token), 200)["data"]["capabilities"]["admin"]
  end

  test "bridge authorization failure is unavailable without credentials and preserves the session" do
    user = create_user(create_role(["forgelab:read", "forgelab:premium"]).role_id)
    assert {:ok, tokens} = Auth.login_plaintext(user.username, @password)

    with_unavailable_relation("sys_role_permission", fn ->
      response = bridge_request(tokens.refresh_token)
      assert_failure_bridge(response, "authorization_unavailable", tokens)
    end)

    assert Session.active?(user.user_id, tokens.refresh_jti)
    assert {:ok, _} = Auth.authenticate_access_token(tokens.token)
    assert response(bridge_request(tokens.refresh_token), 200) =~ ~s("authenticated":true)
  end

  test "bridge session storage failure is distinct from signed out" do
    user = create_user(nil)
    assert {:ok, tokens} = Auth.login_plaintext(user.username, @password)

    with_unavailable_relation("auth_sessions", fn ->
      response = bridge_request(tokens.refresh_token)
      assert_failure_bridge(response, "service_unavailable", tokens)
    end)

    assert Session.active?(user.user_id, tokens.refresh_jti)

    signed_out = response(bridge_request("not-a-valid-token"), 200)
    assert signed_out =~ ~s("status":"signed_out")
    refute signed_out =~ ~s("errorCode")
    refute signed_out =~ ~s("accessToken")
  end

  defp assert_failure_bridge(conn, code, tokens) do
    body = response(conn, 200)
    assert body =~ ~s("authenticated":false)
    assert body =~ ~s("status":"unavailable")
    assert body =~ ~s("errorCode":"#{code}")
    refute body =~ ~s("status":"signed_out")
    refute body =~ ~s("accessToken")
    refute body =~ ~s("access":)
    refute body =~ tokens.refresh_token
    refute body =~ tokens.token
    assert get_resp_header(conn, "cache-control") == ["no-store"]
    assert get_session(conn, LiveViewSessionController.session_key()) == tokens.refresh_token

    assert get_resp_header(conn, "content-security-policy") == [
             "default-src 'none'; base-uri 'none'; frame-ancestors #{@target_origin}; script-src 'unsafe-inline'"
           ]
  end

  defp access_request(token) do
    build_conn()
    |> put_req_header("authorization", "Bearer " <> token)
    |> get("/api/v1/forgelab/access")
  end

  defp bridge_request(refresh_token) do
    build_conn()
    |> init_test_session(%{LiveViewSessionController.session_key() => refresh_token})
    |> get("/forgelab/session?#{URI.encode_query(%{"target_origin" => @target_origin})}")
  end

  defp create_role(permissions) do
    suffix = System.unique_integer([:positive])

    role =
      %SysRole{}
      |> SysRole.changeset(%{
        role_name: "ForgeLab fault #{suffix}",
        role_key: "forgelab_fault_#{suffix}",
        data_scope: "SELF"
      })
      |> Repo.insert!()

    for permission <- permissions do
      row = Repo.get_by!(SysPermission, permission: permission)
      Repo.insert!(%SysRolePermission{role_id: role.role_id, permission_id: row.permission_id})
    end

    role
  end

  defp create_user(role_id) do
    %SysUser{}
    |> SysUser.create_changeset(%{
      username: "forgelab_fault_#{System.unique_integer([:positive])}",
      password: @password,
      role_id: role_id,
      status: 1
    })
    |> Repo.insert!()
  end

  # SQL Sandbox isolates the connection-local temporary relation. Only the
  # selected read sees a real PostgreSQL missing-column error; the actual
  # relation and other connections are not changed.
  defp with_unavailable_relation(relation, check)
       when relation in ["sys_user_role", "sys_role_permission", "auth_sessions"] do
    Repo.query!("CREATE TEMP TABLE #{relation} (fixture_only integer) ON COMMIT DROP")
    Repo.query!("SET LOCAL search_path TO pg_temp, public")

    try do
      check.()
    after
      Repo.query!("SET LOCAL search_path TO public")
      Repo.query!("DROP TABLE pg_temp.#{relation}")
    end
  end
end
