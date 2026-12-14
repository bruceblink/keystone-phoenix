defmodule KeystonePhoenixWeb.ForgeLabSessionControllerTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  alias KeystonePhoenix.Auth
  alias KeystonePhoenix.Authz.{SysPermission, SysRolePermission}
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.User.SysUser
  alias KeystonePhoenixWeb.LiveViewSessionController

  @target_origin "https://lab.likanug.top"

  setup do
    previous = Application.get_env(:keystone_phoenix, :cors_allowed_origins)
    Application.put_env(:keystone_phoenix, :cors_allowed_origins, [@target_origin])

    on_exit(fn -> Application.put_env(:keystone_phoenix, :cors_allowed_origins, previous) end)
    :ok
  end

  @tag :integration
  test "returns an unauthenticated bridge message without a session", %{conn: conn} do
    conn = get(conn, bridge_path())

    assert response(conn, 200) =~ "\"status\":\"signed_out\""
    assert response(conn, 200) =~ "\"targetOrigin\":\"#{@target_origin}\""
    assert get_resp_header(conn, "x-frame-options") == []
    assert get_resp_header(conn, "cache-control") == ["no-store"]
    assert get_resp_header(conn, "pragma") == ["no-cache"]
    assert get_resp_header(conn, "expires") == ["0"]
    assert get_resp_header(conn, "cross-origin-opener-policy") == ["unsafe-none"]

    assert get_resp_header(conn, "content-security-policy") == [
             "default-src 'none'; base-uri 'none'; frame-ancestors #{@target_origin}; script-src 'unsafe-inline'"
           ]
  end

  @tag :integration
  test "preserves the ForgeLab popup opener on the login page", %{conn: conn} do
    conn = get(conn, "/login?forgelab_origin=#{URI.encode(@target_origin)}")

    assert conn.status == 200
    assert get_resp_header(conn, "cross-origin-opener-policy") == ["unsafe-none"]
  end

  @tag :integration
  test "rejects an origin outside the configured allowlist", %{conn: conn} do
    conn = get(conn, "/forgelab/session?target_origin=https%3A%2F%2Fevil.example")

    assert response(conn, 400) == "invalid target origin"
  end

  @tag :integration
  test "reuses the Keystone browser session and posts only an access token", %{conn: conn} do
    user = create_user()
    assert {:ok, tokens} = Auth.login_plaintext(user.username, "Strong!123", true)

    # 从 HTTP 写入真实加密 Cookie，核验 ForgeLab 回调是否重新发送 Cookie。
    credential = LiveViewSessionController.cookie_exchange(@endpoint, tokens.refresh_token)

    conn =
      conn
      |> post("/auth/liveview-session", %{"refreshToken" => credential})
      |> recycle()
      |> get(bridge_path())

    body = response(conn, 200)
    assert body =~ "\"authenticated\":true"
    assert body =~ "\"read\":true"
    refute body =~ tokens.refresh_token
    assert get_resp_header(conn, "set-cookie") == []

    # ForgeLab 回调与控制面板共享会话，访问其中之一不会让另一个页面的凭据失效。
    [_, access_token] = Regex.run(~r/"accessToken":"([^"]+)"/, body)
    assert {:ok, %{user_id: user_id}} = Auth.authenticate_access_token(access_token)
    assert user_id == user.user_id
    assert {:ok, %{user_id: ^user_id}} = Auth.authenticate_access_token(tokens.token)
  end

  @tag :integration
  test "logout bridge revokes and clears the browser session", %{conn: conn} do
    user = create_user()
    assert {:ok, tokens} = Auth.login_plaintext(user.username, "Strong!123", true)

    conn =
      conn
      |> Phoenix.ConnTest.init_test_session(%{
        LiveViewSessionController.session_key() => tokens.refresh_token
      })
      |> put_req_header("referer", @target_origin <> "/")
      |> get(bridge_path("action=logout"))

    assert response(conn, 200) =~ "\"status\":\"logged_out\""
    assert {:error, :invalid_token} = Auth.authenticate_access_token(tokens.token)
  end

  defp bridge_path(query \\ "") do
    "/forgelab/session?#{URI.encode_query(%{"target_origin" => @target_origin})}" <>
      if(query == "", do: "", else: "&" <> query)
  end

  defp create_user do
    role =
      %SysRole{}
      |> SysRole.changeset(%{
        role_name: "ForgeLab bridge #{System.unique_integer([:positive])}",
        role_key: "forgelab_bridge_#{System.unique_integer([:positive])}",
        role_sort: 1,
        data_scope: "SELF",
        status: 1
      })
      |> Repo.insert!()

    for permission <- ["forgelab:read", "forgelab:run"] do
      permission_row = Repo.get_by!(SysPermission, permission: permission)

      Repo.insert!(%SysRolePermission{
        role_id: role.role_id,
        permission_id: permission_row.permission_id
      })
    end

    %SysUser{}
    |> SysUser.create_changeset(%{
      role_id: role.role_id,
      username: "forgelab_bridge_#{System.unique_integer([:positive])}",
      password: "Strong!123",
      status: 1
    })
    |> Repo.insert!()
  end
end
