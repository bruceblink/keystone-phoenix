defmodule KeystonePhoenix.Auth.LiveViewLoginSnapshotTest do
  # Session and MFA writes are verified in a connection-local SQL Sandbox.
  use ExUnit.Case, async: false

  import Ecto.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias KeystonePhoenix.{Auth, Identity, Repo}
  alias KeystonePhoenix.Auth.{AuthSession, LoginAuthorization, Mfa, RefreshToken, Session}
  alias KeystonePhoenix.Auth.Mfa.{Challenge, RecoveryCode, RecoveryRecord, Totp}
  alias KeystonePhoenix.User.SysUser
  alias KeystonePhoenixWeb.AuthTokenResponse
  alias KeystonePhoenixWeb.Live.Authentication

  @password "Fixture-pass-123!"

  setup do
    assert :ok = Sandbox.checkout(Repo)
    :ok
  end

  test "LiveView login carries the shared snapshot and API login keeps its previous shape" do
    user = create_user()
    assert {:ok, api} = Auth.login_plaintext(user.username, @password)
    refute Map.has_key?(api, :auth_context)

    assert {:ok, tokens} = Auth.login_plaintext(user.username, @password, true, :liveview)
    assert {:ok, expected} = LoginAuthorization.current_login_authorization_result(user)

    assert {:ok, snapshot} =
             Authentication.context_result(expected["userInfo"], expected["permissions"])

    assert tokens.auth_context == snapshot
    assert Session.active?(user.user_id, tokens.refresh_jti)
    refute Map.has_key?(AuthTokenResponse.to_map(tokens), "auth_context")
  end

  test "new session is not created if the initial snapshot query fails after projection" do
    user = create_user()

    with_snapshot_failure(fn ->
      assert {:error, :unavailable} =
               Auth.login_plaintext(user.username, @password, false, :liveview)
    end)

    assert_no_session(user)
    assert {:ok, tokens} = Auth.login_plaintext(user.username, @password, false, :liveview)
    assert is_map(tokens.auth_context)
  end

  test "failed forced LiveView login preserves the original session and refresh family" do
    user = create_user()
    assert {:ok, initial} = Auth.login_plaintext(user.username, @password, false, :liveview)

    with_snapshot_failure(fn ->
      assert {:error, :unavailable} =
               Auth.login_plaintext(user.username, @password, true, :liveview)
    end)

    assert Session.active?(user.user_id, initial.refresh_jti)
    assert {:ok, _} = Auth.authenticate_access_token(initial.token)
    assert 1 == Repo.aggregate(from(s in AuthSession, where: s.user_id == ^user.user_id), :count)
    assert 1 == Repo.aggregate(from(t in RefreshToken, where: t.user_id == ^user.user_id), :count)
  end

  test "failed MFA snapshot rolls back challenge consumption and recovery code use" do
    user = create_user()
    session_id = Identity.v7()

    assert {:ok, enrollment} =
             Mfa.begin_enrollment(user.user_id, user.username, "web", session_id)

    assert {:ok, %{recovery_codes: [recovery | _]}} =
             Mfa.verify_enrollment(
               user.user_id,
               enrollment.challenge_id,
               "web",
               session_id,
               Totp.code(enrollment.secret, System.system_time(:second))
             )

    assert {:ok, :ok} = Mfa.set_required(user.user_id, true)

    assert {:mfa_required, %{challenge: challenge}} =
             Auth.login_plaintext(user.username, @password, false, :liveview)

    with_snapshot_failure(fn ->
      assert {:error, :unavailable} =
               Auth.complete_mfa_login(
                 user.username,
                 challenge.id,
                 "web",
                 recovery,
                 false,
                 nil,
                 :liveview
               )
    end)

    assert_no_session(user)
    assert Repo.get!(Challenge, challenge.id).consumed_at == nil

    record =
      Repo.get_by!(RecoveryRecord, user_id: user.user_id, code_hash: RecoveryCode.hash(recovery))

    assert record.used_at == nil

    assert {:ok, %{tokens: tokens, verification: %{amr: "recovery"}}} =
             Auth.complete_mfa_login(
               user.username,
               challenge.id,
               "web",
               recovery,
               false,
               nil,
               :liveview
             )

    assert is_map(tokens.auth_context)
    assert Session.active?(user.user_id, tokens.refresh_jti)
    assert Repo.get!(Challenge, challenge.id).consumed_at != nil
    assert Repo.get!(RecoveryRecord, record.id).used_at != nil
  end

  defp create_user do
    %SysUser{}
    |> SysUser.create_changeset(%{
      username: "snapshot_fixture_#{System.unique_integer([:positive])}",
      password: @password,
      status: 1
    })
    |> Repo.insert!()
  end

  defp assert_no_session(user) do
    refute Repo.exists?(from s in AuthSession, where: s.user_id == ^user.user_id)
    refute Repo.exists?(from t in RefreshToken, where: t.user_id == ^user.user_id)
  end

  # The first three membership reads belong to the complete roleless login
  # projection. Only the subsequent initial snapshot sees the invalid relation.
  # A temporary table and transaction-local search path do not affect other
  # PostgreSQL connections or the actual schema.
  defp with_snapshot_failure(check) do
    Repo.query!("CREATE TEMP TABLE sys_user_role (fixture_only integer) ON COMMIT DROP")
    Repo.query!("SET LOCAL search_path TO public, pg_temp")
    ref = make_ref()
    handler = {__MODULE__, ref}

    assert :ok =
             :telemetry.attach(
               handler,
               Repo.config()[:telemetry_prefix] ++ [:query],
               &__MODULE__.fail_snapshot/4,
               {self(), ref}
             )

    try do
      check.()
      assert_receive {^ref, :snapshot_fault_enabled, true}
      assert_receive {^ref, :snapshot_read_failed}
    after
      :telemetry.detach(handler)
      Process.delete({ref, :reads})
      Repo.query!("SET LOCAL search_path TO public")
      Repo.query!("DROP TABLE pg_temp.sys_user_role")
    end
  end

  @doc false
  def fail_snapshot(_event, _measurements, metadata, {owner, ref}) do
    if self() == owner and metadata.repo == Repo do
      case {metadata.source, metadata.result} do
        {"sys_user_role", {:ok, _}} ->
          count = Process.get({ref, :reads}, 0) + 1
          Process.put({ref, :reads}, count)

          if count == 3 do
            Repo.query!("SET LOCAL search_path TO pg_temp, public")
            send(owner, {ref, :snapshot_fault_enabled, Repo.in_transaction?()})
          end

        {"sys_user_role", {:error, %Postgrex.Error{postgres: %{code: :undefined_column}}}} ->
          send(owner, {ref, :snapshot_read_failed})

        _ ->
          :ok
      end
    end
  end
end
