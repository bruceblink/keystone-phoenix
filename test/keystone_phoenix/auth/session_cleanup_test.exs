defmodule KeystonePhoenix.Auth.SessionCleanupTest do
  use KeystonePhoenix.DataCase, async: false

  alias KeystonePhoenix.Auth.AuthSession
  alias KeystonePhoenix.Auth.Session
  alias KeystonePhoenix.Identity
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.User.SysUser

  test "removes expired sessions but keeps active sessions" do
    now = DateTime.utc_now()
    user = insert_user()

    expired =
      Repo.insert!(%AuthSession{
        id: Identity.v7(),
        user_id: user.user_id,
        client_id: "web",
        jti: Identity.v7(),
        access_token_id: Identity.v7(),
        refresh_family_id: Identity.v7(),
        refresh_expires_at: DateTime.add(now, -60, :second),
        idle_expires_at: DateTime.add(now, -60, :second),
        last_seen_at: now,
        expires_at: DateTime.add(now, -60, :second),
        active: false
      })

    active =
      Repo.insert!(%AuthSession{
        id: Identity.v7(),
        user_id: user.user_id,
        client_id: "web",
        jti: Identity.v7(),
        access_token_id: Identity.v7(),
        refresh_family_id: Identity.v7(),
        refresh_expires_at: DateTime.add(now, 60, :second),
        idle_expires_at: DateTime.add(now, 60, :second),
        last_seen_at: now,
        expires_at: DateTime.add(now, 60, :second),
        active: true
      })

    assert {:ok, 1} = Session.cleanup_expired()
    assert Repo.get(AuthSession, expired.id).active == false
    assert Repo.get(AuthSession, active.id)
  end

  test "expired active sessions are rejected before the background cleanup runs" do
    now = DateTime.utc_now()
    user = insert_user()
    expiry = DateTime.add(now, -1, :second)

    expired =
      Repo.insert!(%AuthSession{
        id: Identity.v7(),
        user_id: user.user_id,
        client_id: "web",
        jti: Identity.v7(),
        access_token_id: Identity.v7(),
        refresh_family_id: Identity.v7(),
        refresh_expires_at: expiry,
        idle_expires_at: expiry,
        last_seen_at: expiry,
        expires_at: expiry,
        active: true
      })

    refute Session.valid?(expired.id, user.user_id)
    refute Session.active_access?(user.user_id, expired.access_token_id)
    assert Repo.get!(AuthSession, expired.id).active
    assert {:ok, 1} = Session.cleanup_expired()
    refute Repo.get!(AuthSession, expired.id).active
  end

  defp insert_user do
    %SysUser{}
    |> SysUser.create_changeset(%{
      username: "cleanup_#{System.unique_integer([:positive])}",
      password: "Strong!123",
      status: 1
    })
    |> Repo.insert!()
  end
end
