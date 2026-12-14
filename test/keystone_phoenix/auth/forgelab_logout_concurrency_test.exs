defmodule KeystonePhoenix.Auth.ForgeLabLogoutConcurrencyTest do
  # These fixtures are committed in a dedicated test database so independent
  # PostgreSQL connections can contend for the actual session/user locks.
  use ExUnit.Case, async: false

  import Ecto.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias KeystonePhoenix.{Auth, Repo}

  alias KeystonePhoenix.Auth.{
    AuthSession,
    BrowserSession,
    RefreshToken,
    RefreshTokenEvent,
    Session,
    SessionRevocation
  }

  alias KeystonePhoenix.User.SysUser

  @password "Concurrent-logout!123"

  setup do
    fixture =
      unboxed(fn ->
        user =
          %SysUser{}
          |> SysUser.create_changeset(%{
            username: "forgelab_logout_race_#{System.unique_integer([:positive])}",
            password: @password,
            status: 1
          })
          |> Repo.insert!()

        assert {:ok, tokens} = Auth.login_plaintext(user.username, @password)
        session = Repo.get!(AuthSession, tokens.session_id)
        %{user: user, tokens: tokens, family: session.refresh_family_id}
      end)

    on_exit(fn ->
      unboxed(fn ->
        Repo.delete_all(from e in RefreshTokenEvent, where: e.user_id == ^fixture.user.user_id)
        Repo.delete_all(from s in AuthSession, where: s.user_id == ^fixture.user.user_id)
        Repo.delete_all(from u in SysUser, where: u.user_id == ^fixture.user.user_id)
      end)
    end)

    {:ok, fixture}
  end

  test "rotation commits first, then old-cookie logout revokes the rotated family", f do
    assert {{:ok, rotated}, {:ok, :revoked}} =
             ordered(f, fn -> Auth.refresh(f.tokens.refresh_token) end, fn -> logout(f) end)

    assert rotated.session_id == f.tokens.session_id
    assert rotated.refresh_jti != f.tokens.refresh_jti
    assert_revoked(f, [f.tokens.token, rotated.token], 2)
    assert revoked_events(f) == 1
  end

  test "logout commits first and a waiting refresh cannot revive the family", f do
    assert {{:ok, :revoked}, {:error, :invalid_refresh_token}} =
             ordered(f, fn -> logout(f) end, fn -> Auth.refresh(f.tokens.refresh_token) end)

    assert_revoked(f, [f.tokens.token], 1)
    assert revoked_events(f) == 1
  end

  test "browser restoration commits first, then logout invalidates the restored access", f do
    assert {{:ok, %{token: restored}}, {:ok, :revoked}} =
             ordered(f, fn -> BrowserSession.restore(f.tokens.refresh_token) end, fn ->
               logout(f)
             end)

    assert_revoked(f, [f.tokens.token, restored], 1)
    assert revoked_events(f) == 1
  end

  test "logout commits first and waiting browser restoration cannot extend the session", f do
    assert {{:ok, :revoked}, {:error, :invalid_refresh_token}} =
             ordered(f, fn -> logout(f) end, fn ->
               BrowserSession.restore(f.tokens.refresh_token)
             end)

    assert_revoked(f, [f.tokens.token], 1)
    assert revoked_events(f) == 1
  end

  test "two overlapping logout requests produce only one revocation event", f do
    assert {{:ok, :revoked}, {:ok, :signed_out}} =
             ordered(f, fn -> logout(f) end, fn -> logout(f) end)

    assert_revoked(f, [f.tokens.token], 1)
    assert revoked_events(f) == 1
  end

  test "replacement login commits first and waiting old-cookie logout cannot revoke it", f do
    assert {{:ok, replacement}, {:ok, :signed_out}} =
             ordered(
               f,
               fn -> Auth.login_plaintext(f.user.username, @password, true) end,
               fn -> logout(f) end
             )

    refute replacement.session_id == f.tokens.session_id
    assert_revoked(f, [f.tokens.token], 1)

    unboxed(fn ->
      assert Session.active?(f.user.user_id, replacement.refresh_jti)
      assert {:ok, _} = Auth.authenticate_access_token(replacement.token)

      assert 1 ==
               Repo.aggregate(
                 from(s in AuthSession,
                   where:
                     s.user_id == ^f.user.user_id and s.active == true and is_nil(s.revoked_at)
                 ),
                 :count
               )
    end)
  end

  defp logout(f), do: SessionRevocation.browser_logout(f.tokens.refresh_token)

  # First operation owns a real transaction's advisory lock. The second runs
  # on a separate connection. Release only after PostgreSQL reports that exact
  # backend blocked on the first backend's advisory lock. No scheduling sleeps
  # determine the commit order; the short poll only observes actual lock state.
  defp ordered(f, first, second) do
    parent = self()
    ref = make_ref()

    holder =
      Task.async(fn ->
        unboxed(fn ->
          Repo.transaction(
            fn ->
              Session.lock_user(f.user.user_id)
              send(parent, {ref, :held, backend_pid()})

              receive do
                {^ref, :execute} -> first.()
              after
                25_000 -> Repo.rollback(:test_lock_timeout)
              end
            end,
            timeout: 30_000
          )
        end)
      end)

    try do
      assert_receive {^ref, :held, owner_pid}, 5_000

      waiter =
        Task.async(fn ->
          unboxed(fn ->
            send(parent, {ref, :waiting, backend_pid()})
            second.()
          end)
        end)

      try do
        assert_receive {^ref, :waiting, waiter_pid}, 5_000
        refute owner_pid == waiter_pid

        assert :ok =
                 await_advisory_block(
                   owner_pid,
                   waiter_pid,
                   System.monotonic_time(:millisecond) + 10_000
                 )

        send(holder.pid, {ref, :execute})

        assert {:ok, result} = Task.await(holder, 15_000)
        {result, Task.await(waiter, 15_000)}
      after
        if Process.alive?(waiter.pid), do: Task.shutdown(waiter, :brutal_kill)
      end
    after
      if Process.alive?(holder.pid), do: Task.shutdown(holder, :brutal_kill)
    end
  end

  defp backend_pid do
    %{rows: [[pid]]} = Repo.query!("SELECT pg_backend_pid()")
    pid
  end

  defp await_advisory_block(owner_pid, waiter_pid, deadline) do
    %{rows: [[blocked]]} =
      unboxed(fn ->
        Repo.query!(
          """
          SELECT EXISTS (
            SELECT 1 FROM pg_stat_activity
            WHERE pid = $1 AND wait_event_type = 'Lock' AND wait_event = 'advisory'
              AND $2 = ANY(pg_blocking_pids(pid))
          )
          """,
          [waiter_pid, owner_pid]
        )
      end)

    cond do
      blocked ->
        :ok

      System.monotonic_time(:millisecond) >= deadline ->
        {:error, :advisory_wait_not_observed}

      true ->
        Process.sleep(10)
        await_advisory_block(owner_pid, waiter_pid, deadline)
    end
  end

  defp assert_revoked(f, access_tokens, expected_refresh_count) do
    unboxed(fn ->
      session = Repo.get!(AuthSession, f.tokens.session_id)
      refute session.active
      refute is_nil(session.revoked_at)
      tokens = Repo.all(from t in RefreshToken, where: t.refresh_family_id == ^f.family)
      assert length(tokens) == expected_refresh_count
      assert Enum.all?(tokens, &(!is_nil(&1.revoked_at)))

      for token <- access_tokens do
        assert {:error, :invalid_token} = Auth.authenticate_access_token(token)
      end

      assert {:error, :invalid_refresh_token} = BrowserSession.restore(f.tokens.refresh_token)
    end)
  end

  defp revoked_events(f) do
    unboxed(fn ->
      Repo.aggregate(
        from(e in RefreshTokenEvent,
          where: e.refresh_family_id == ^f.family and e.event_type == "REVOKED"
        ),
        :count
      )
    end)
  end

  defp unboxed(fun), do: Sandbox.unboxed_run(Repo, fun)
end
