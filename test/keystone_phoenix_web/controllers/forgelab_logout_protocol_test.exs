defmodule KeystonePhoenixWeb.ForgeLabLogoutProtocolTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  alias KeystonePhoenix.{Auth, Repo}
  alias KeystonePhoenix.Auth.Session
  alias KeystonePhoenix.User.SysUser
  alias KeystonePhoenixWeb.LiveViewSessionController

  @origin "https://lab.likanug.top"
  @other "https://admin.example.test"
  @path "/forgelab/session/logout"
  @password "Fixture-pass-123!"

  setup do
    previous = Application.get_env(:keystone_phoenix, :cors_allowed_origins)
    Application.put_env(:keystone_phoenix, :cors_allowed_origins, [@origin, @other])
    on_exit(fn -> Application.put_env(:keystone_phoenix, :cors_allowed_origins, previous) end)
    :ok
  end

  test "credentialed preflight is scoped to the exact logout endpoint" do
    conn =
      build_conn()
      |> put_req_header("origin", @origin)
      |> put_req_header("access-control-request-method", "POST")
      |> put_req_header("access-control-request-headers", "content-type")
      |> options(@path)

    assert response(conn, 204) == ""
    assert get_resp_header(conn, "access-control-allow-origin") == [@origin]
    assert get_resp_header(conn, "access-control-allow-credentials") == ["true"]
    assert get_resp_header(conn, "access-control-allow-methods") == ["POST,OPTIONS"]
    assert get_resp_header(conn, "access-control-allow-headers") == ["content-type"]
    assert get_resp_header(conn, "cache-control") == ["no-store"]

    other =
      build_conn()
      |> put_req_header("origin", @origin)
      |> options("/api/v1/forgelab/access")

    assert other.status == 204
    assert get_resp_header(other, "access-control-allow-credentials") == []
  end

  test "POST rejects absent, null, unlisted, mismatched and duplicate Origin before revocation" do
    {user, tokens} = login()

    for origins <- [[], ["null"], ["https://evil.example"], [@other], [@origin, @origin]] do
      conn = cookie_connection(tokens)
      headers = Enum.map(origins, &{"origin", &1}) ++ conn.req_headers

      conn =
        %{conn | req_headers: headers}
        |> json_logout(%{"target_origin" => @origin})

      assert conn.status == 403
      assert get_resp_header(conn, "cache-control") == ["no-store"]
      assert get_session(conn, LiveViewSessionController.session_key()) == tokens.refresh_token
      assert_active(user, tokens)
    end
  end

  test "POST rejects simple forms and query-only or mismatched body targets" do
    {user, tokens} = login()

    simple =
      cookie_connection(tokens)
      |> put_req_header("origin", @origin)
      |> post(@path, %{"target_origin" => @origin})

    assert simple.status == 403

    query_only =
      cookie_connection(tokens)
      |> put_req_header("origin", @origin)
      |> put_req_header("content-type", "application/json")
      |> post(@path <> "?" <> URI.encode_query(%{"target_origin" => @origin}), "{}")

    assert query_only.status == 403

    mismatched =
      cookie_connection(tokens)
      |> put_req_header("origin", @origin)
      |> json_logout(%{"target_origin" => @other})

    assert mismatched.status == 403
    assert_active(user, tokens)
  end

  test "legacy GET rejects query-only, hostile or mismatched browser sources" do
    {user, tokens} = login()

    for headers <- [
          [],
          [{"referer", "https://evil.example/"}],
          [{"referer", @other <> "/"}],
          [{"referer", @origin <> ".evil.example/"}],
          [{"referer", @origin <> ":444/"}],
          [{"referer", @origin <> "/"}, {"origin", @other}]
        ] do
      conn =
        Enum.reduce(headers, cookie_connection(tokens), fn {key, value}, conn ->
          put_req_header(conn, key, value)
        end)
        |> get(legacy_path())

      assert conn.status == 403
      assert get_session(conn, LiveViewSessionController.session_key()) == tokens.refresh_token
      assert_active(user, tokens)
    end
  end

  test "legacy GET with exact trusted Referer remains compatible" do
    {_user, tokens} = login()

    conn =
      cookie_connection(tokens)
      |> put_req_header("referer", @origin <> "/workspace?view=home")
      |> get(legacy_path())

    assert response(conn, 200) =~ ~s("status":"logged_out")
    assert {:error, :invalid_token} = Auth.authenticate_access_token(tokens.token)
  end

  test "credentialed JSON logout uses the real encrypted cookie and confirms revocation" do
    {_user, tokens} = login()
    credential = LiveViewSessionController.cookie_exchange(@endpoint, tokens.refresh_token)

    browser =
      build_conn()
      |> post("/auth/liveview-session", %{"refreshToken" => credential})
      |> recycle()

    denied =
      browser
      |> put_req_header("origin", @other)
      |> json_logout(%{"target_origin" => @origin})

    assert denied.status == 403
    assert {:ok, _user} = Auth.authenticate_access_token(tokens.token)

    confirmed =
      denied
      |> recycle()
      |> put_req_header("origin", @origin)
      |> json_logout(%{"target_origin" => @origin})

    assert json_response(confirmed, 200)["status"] == "logged_out"
    assert get_resp_header(confirmed, "access-control-allow-origin") == [@origin]
    assert get_resp_header(confirmed, "access-control-allow-credentials") == ["true"]
    assert {:error, :invalid_token} = Auth.authenticate_access_token(tokens.token)
    assert is_nil(get_session(confirmed, LiveViewSessionController.session_key()))

    restored =
      confirmed
      |> recycle()
      |> get("/forgelab/session?" <> URI.encode_query(%{"target_origin" => @origin}))

    assert response(restored, 200) =~ ~s("status":"signed_out")
  end

  defp json_logout(conn, body) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post(@path, Jason.encode!(body))
  end

  defp legacy_path,
    do:
      "/forgelab/session?" <>
        URI.encode_query(%{"target_origin" => @origin, "action" => "logout"})

  defp cookie_connection(tokens),
    do:
      init_test_session(build_conn(), %{
        LiveViewSessionController.session_key() => tokens.refresh_token
      })

  defp assert_active(user, tokens) do
    assert Session.active?(user.user_id, tokens.refresh_jti)
    assert {:ok, _user} = Auth.authenticate_access_token(tokens.token)
  end

  defp login do
    user =
      %SysUser{}
      |> SysUser.create_changeset(%{
        username: "logout_protocol_#{System.unique_integer([:positive])}",
        password: @password,
        status: 1
      })
      |> Repo.insert!()

    assert {:ok, tokens} = Auth.login_plaintext(user.username, @password)
    {user, tokens}
  end
end
