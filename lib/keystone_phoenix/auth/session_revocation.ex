defmodule KeystonePhoenix.Auth.SessionRevocation do
  @moduledoc "Refresh-family persistence and confirmed browser logout."

  import Ecto.Query

  alias KeystonePhoenix.Auth.{AuthSession, RefreshToken, RefreshTokenEvent, Session}
  alias KeystonePhoenix.{Identity, Repo}

  @doc """
  Revokes only the persisted family bound to an encrypted browser cookie.

  An exact stored refresh-token digest is sufficient for revocation, never
  authentication. This also permits an expired or rotated cookie to revoke
  its own family, without affecting a replacement login or depending on JWT
  verification availability. Re-read the binding under the login/refresh lock.
  """
  def browser_logout(refresh_token) when is_binary(refresh_token) and refresh_token != "" do
    digest = RefreshToken.hash(refresh_token)

    case Repo.one(
           from token in RefreshToken, where: token.token_hash == ^digest, select: token.user_id
         ) do
      nil ->
        {:ok, :signed_out}

      user_id ->
        Session.with_user_lock(user_id, fn ->
          revoke_browser_family(user_id, digest)
        end)
    end
  rescue
    _error in [DBConnection.ConnectionError, DBConnection.OwnershipError, Postgrex.Error] ->
      {:error, :unavailable}
  end

  def browser_logout(_refresh_token), do: {:ok, :signed_out}

  defp revoke_browser_family(user_id, digest) do
    session =
      Repo.one(
        from session in AuthSession,
          join: refresh in RefreshToken,
          on:
            refresh.session_id == session.id and
              refresh.refresh_family_id == session.refresh_family_id,
          where:
            session.user_id == ^user_id and refresh.user_id == ^user_id and
              refresh.token_hash == ^digest,
          lock: "FOR UPDATE",
          select: session
      )

    case session do
      nil ->
        {:ok, :signed_out}

      %AuthSession{} = session ->
        if revocation_needed?(session) do
          now = DateTime.utc_now()
          :ok = revoke_family(session.refresh_family_id, now)

          :ok =
            record_event(
              session.jti,
              user_id,
              session.refresh_family_id,
              "REVOKED",
              session.client_id,
              nil
            )

          {:ok, :revoked}
        else
          {:ok, :signed_out}
        end
    end
  end

  defp revocation_needed?(session) do
    session.active or is_nil(session.revoked_at) or
      Repo.exists?(
        from token in RefreshToken,
          where:
            token.refresh_family_id == ^session.refresh_family_id and is_nil(token.revoked_at)
      )
  end

  @doc "Revokes a family; callers requiring atomicity must hold the transaction and user lock."
  def revoke_family(family_id, now) do
    Repo.update_all(from(token in RefreshToken, where: token.refresh_family_id == ^family_id),
      set: [revoked_at: now]
    )

    Repo.update_all(from(session in AuthSession, where: session.refresh_family_id == ^family_id),
      set: [active: false, revoked_at: now]
    )

    :ok
  end

  @doc "Persists an event; the caller's transaction determines its atomic boundary."
  def record_event(token_id, user_id, family_id, event_type, client_id, detail) do
    Repo.insert!(%RefreshTokenEvent{
      id: Identity.v7(),
      token_id: token_id,
      user_id: user_id,
      refresh_family_id: family_id,
      event_type: event_type,
      client_id: client_id,
      detail: detail
    })

    :ok
  end
end
