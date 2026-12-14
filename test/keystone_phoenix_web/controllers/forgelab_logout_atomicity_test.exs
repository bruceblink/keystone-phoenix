defmodule KeystonePhoenixWeb.ForgeLabLogoutAtomicityTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  import Ecto.Query

  alias KeystonePhoenix.{Auth, Repo}
  alias KeystonePhoenix.Auth.{AuthSession, RefreshToken, RefreshTokenEvent, Session}
  alias KeystonePhoenix.User.SysUser
  alias KeystonePhoenixWeb.LiveViewSessionController

  @origin "https://lab.likanug.top"
  @password "Fixture-pass-123!"

  setup do
    previous = Application.get_env(:keystone_phoenix, :cors_allowed_origins)
    Application.put_env(:keystone_phoenix, :cors_allowed_origins, [@origin])
    on_exit(fn -> Application.put_env(:keystone_phoenix, :cors_allowed_origins, previous) end)
    :ok
  end

  test "confirmed logout revokes the family and emits one event even on repeated requests" do
    user = create_user()
    tokens = login(user)
    session = Repo.get!(AuthSession, tokens.session_id)

    assert_confirmed(logout(tokens.refresh_token))
    assert_revoked(session)
    assert {:error, :invalid_token} = Auth.authenticate_access_token(tokens.token)
    assert {:error, :invalid_refresh_token} = Auth.refresh(tokens.refresh_token)
    assert 1 == revoked_events(session)

    assert_confirmed(logout(tokens.refresh_token))
    assert 1 == revoked_events(session)
  end

  test "a rotated cookie revokes its own family without requiring a current jti" do
    user = create_user()
    first = login(user)
    assert {:ok, rotated} = Auth.refresh(first.refresh_token)
    assert rotated.session_id == first.session_id
    assert rotated.refresh_jti != first.refresh_jti
    session = Repo.get!(AuthSession, first.session_id)

    assert_confirmed(logout(first.refresh_token))
    assert_revoked(session)
    assert {:error, :invalid_token} = Auth.authenticate_access_token(rotated.token)
    assert 1 == revoked_events(session)
  end

  test "old cookie cannot revoke a replacement login" do
    user = create_user()
    old = login(user)
    assert {:ok, replacement} = Auth.login_plaintext(user.username, @password, true)
    assert replacement.session_id != old.session_id

    assert_confirmed(logout(old.refresh_token))
    assert Session.active?(user.user_id, replacement.refresh_jti)
    assert {:ok, _user} = Auth.authenticate_access_token(replacement.token)
    assert 0 == revoked_events(Repo.get!(AuthSession, replacement.session_id))
  end

  test "unknown and absent cookies are idempotent and do not affect another session" do
    user = create_user()
    tokens = login(user)

    assert_confirmed(logout("unknown-cookie-fixture"))
    assert_confirmed(logout(nil))
    assert Session.active?(user.user_id, tokens.refresh_jti)
    assert {:ok, _user} = Auth.authenticate_access_token(tokens.token)
  end

  test "unavailable digest lookup retains cookie and does not falsely acknowledge logout" do
    user = create_user()
    tokens = login(user)
    session = Repo.get!(AuthSession, tokens.session_id)

    with_shadowed_relation("auth_refresh_tokens", fn ->
      assert_unavailable(logout(tokens.refresh_token), tokens.refresh_token)
    end)

    assert_active(session, tokens)
    assert_confirmed(logout(tokens.refresh_token))
    assert_revoked(session)
  end

  test "event write failure after session and token writes rolls back both and preserves retry" do
    user = create_user()
    tokens = login(user)
    session = Repo.get!(AuthSession, tokens.session_id)
    ref = make_ref()
    handler = {__MODULE__, ref}

    assert :ok =
             :telemetry.attach(
               handler,
               Repo.config()[:telemetry_prefix] ++ [:query],
               &__MODULE__.observe_revocation/4,
               {self(), ref}
             )

    try do
      with_shadowed_relation("auth_refresh_token_events", fn ->
        assert_unavailable(logout(tokens.refresh_token), tokens.refresh_token)
        assert_receive {^ref, :refresh_update, true}
        assert_receive {^ref, :session_update, true}
        assert_receive {^ref, :event_failed}
      end)
    after
      :telemetry.detach(handler)
    end

    assert_active(session, tokens)
    assert 0 == revoked_events(session)
    assert_confirmed(logout(tokens.refresh_token))
    assert_revoked(session)
    assert 1 == revoked_events(session)
  end

  defp logout(refresh_token) do
    build_conn()
    |> init_test_session(%{LiveViewSessionController.session_key() => refresh_token})
    |> put_req_header("origin", @origin)
    |> put_req_header("content-type", "application/json")
    |> post("/forgelab/session/logout", Jason.encode!(%{"target_origin" => @origin}))
  end

  defp assert_confirmed(conn) do
    body = json_response(conn, 200)

    assert body == %{
             "type" => "keystone-forgelab-session",
             "authenticated" => false,
             "status" => "logged_out",
             "targetOrigin" => @origin
           }

    assert is_nil(get_session(conn, LiveViewSessionController.session_key()))
    assert get_resp_header(conn, "cache-control") == ["no-store"]
  end

  defp assert_unavailable(conn, refresh_token) do
    body = json_response(conn, 503)

    assert body == %{
             "type" => "keystone-forgelab-session",
             "authenticated" => false,
             "status" => "unavailable",
             "errorCode" => "service_unavailable",
             "targetOrigin" => @origin
           }

    refute conn.resp_body =~ refresh_token
    assert get_session(conn, LiveViewSessionController.session_key()) == refresh_token
    assert get_resp_header(conn, "cache-control") == ["no-store"]
  end

  defp assert_active(session, tokens) do
    persisted = Repo.get!(AuthSession, session.id)
    assert persisted.active
    assert is_nil(persisted.revoked_at)
    assert is_nil(Repo.get!(RefreshToken, tokens.refresh_jti).revoked_at)
    assert {:ok, _user} = Auth.authenticate_access_token(tokens.token)
  end

  defp assert_revoked(session) do
    persisted = Repo.get!(AuthSession, session.id)
    refute persisted.active
    refute is_nil(persisted.revoked_at)

    refute Repo.exists?(
             from t in RefreshToken,
               where: t.refresh_family_id == ^session.refresh_family_id and is_nil(t.revoked_at)
           )
  end

  defp revoked_events(session) do
    Repo.aggregate(
      from(e in RefreshTokenEvent,
        where: e.refresh_family_id == ^session.refresh_family_id and e.event_type == "REVOKED"
      ),
      :count
    )
  end

  defp create_user do
    %SysUser{}
    |> SysUser.create_changeset(%{
      username: "logout_fixture_#{System.unique_integer([:positive])}",
      password: @password,
      status: 1
    })
    |> Repo.insert!()
  end

  defp login(user) do
    assert {:ok, tokens} = Auth.login_plaintext(user.username, @password)
    tokens
  end

  # The SQL Sandbox connection sees a deliberately incompatible temporary
  # relation; other connections and the real schema remain unchanged.
  defp with_shadowed_relation(relation, check)
       when relation in ["auth_refresh_tokens", "auth_refresh_token_events"] do
    Repo.query!("CREATE TEMP TABLE #{relation} (fixture_only integer) ON COMMIT DROP")
    Repo.query!("SET LOCAL search_path TO pg_temp, public")

    try do
      check.()
    after
      Repo.query!("SET LOCAL search_path TO public")
      Repo.query!("DROP TABLE pg_temp.#{relation}")
    end
  end

  @doc false
  def observe_revocation(_event, _measurements, metadata, {owner, ref}) do
    if self() == owner and metadata.repo == Repo do
      case {metadata.source, metadata.result} do
        {"auth_refresh_tokens", {:ok, %Postgrex.Result{command: :update, num_rows: rows}}}
        when rows > 0 ->
          send(owner, {ref, :refresh_update, Repo.in_transaction?()})

        {"auth_sessions", {:ok, %Postgrex.Result{command: :update, num_rows: rows}}}
        when rows > 0 ->
          send(owner, {ref, :session_update, Repo.in_transaction?()})

        {"auth_refresh_token_events",
         {:error, %Postgrex.Error{postgres: %{code: :undefined_column}}}} ->
          send(owner, {ref, :event_failed})

        _ ->
          :ok
      end
    end
  end
end
