defmodule KeystonePhoenix.Auth.BrowserSession do
  @moduledoc "从加密浏览器 Cookie 恢复活动会话，供 LiveView 和 ForgeLab 使用。"

  import Ecto.Query

  alias KeystonePhoenix.Auth.{AuthSession, RefreshToken, Session, Token}
  alias KeystonePhoenix.Auth.Mfa.EnrollmentRecovery
  alias KeystonePhoenix.{Repo, User}

  @doc "核验 Cookie 中的当前刷新令牌，延长空闲期限并签发短期访问令牌。"
  def restore(refresh_token), do: restore(refresh_token, nil)

  @doc "仅恢复有服务端 MFA enrollment 记录的同一浏览器会话。"
  def restore_after_permission_change(access_token, refresh_token) do
    with {:ok, claims} <- Token.verify(access_token, Token.access_type()) do
      restore(refresh_token, claims)
    end
  end

  defp restore(refresh_token, previous_access) do
    with {:ok, %{"sub" => user_id, "sid" => session_id, "jti" => token_id, "exp" => exp}} <-
           Token.verify(refresh_token, Token.refresh_type()) do
      token_hash = RefreshToken.hash(refresh_token)

      Session.with_user_lock(user_id, fn ->
        restore_active(user_id, session_id, token_id, token_hash, previous_access, exp)
      end)
    else
      _ -> {:error, :invalid_refresh_token}
    end
  end

  # 页面重载和连接恢复会共用一个 Cookie。使用当前令牌恢复会话时保留令牌版本，
  # 让多个页面都能连接。REST 刷新接口仍由 Session.rotate/5 处理令牌轮换和重用。
  defp restore_active(user_id, session_id, token_id, token_hash, previous_access, exp) do
    now = DateTime.utc_now()

    with {%AuthSession{} = session, %RefreshToken{} = refresh} <-
           find_active_credentials(user_id, session_id, token_id, token_hash, now),
         {:ok, %{status: 1} = user} <- User.get_user(user_id),
         now <- DateTime.utc_now(),
         true <- exp > DateTime.to_unix(now) and not RefreshToken.expired?(refresh, session, now),
         true <- recoverable_access?(previous_access, session, user, now),
         {:ok, access} <- Token.issue_browser_access(user, session) do
      idle_expires_at = AuthSession.idle_deadline(now, session.refresh_expires_at)

      refresh |> Ecto.Changeset.change(idle_expires_at: idle_expires_at) |> Repo.update!()

      session
      |> Ecto.Changeset.change(idle_expires_at: idle_expires_at, last_seen_at: now)
      |> Repo.update!()

      {:ok, %{user: user, token: access.token}}
    else
      {:error, {:token_configuration, _reason}} -> {:error, :unavailable}
      _ -> {:error, :invalid_refresh_token}
    end
  end

  # 普通 Cookie 恢复不需要旧 access token。连接内恢复不能复活已替换的令牌。
  defp recoverable_access?(nil, _session, _user, _now), do: true

  defp recoverable_access?(claims, session, user, now) do
    claims["exp"] > DateTime.to_unix(now) and
      claims["sub"] == user.user_id and claims["sid"] == session.id and
      claims["client_id"] == session.client_id and
      Token.session_access_token_id(claims) == session.access_token_id and
      EnrollmentRecovery.allowed?(claims, session, user, now)
  end

  # 恢复和刷新轮换均先取得同一用户锁，再读取并锁定会话和令牌记录。
  defp find_active_credentials(user_id, session_id, token_id, token_hash, now) do
    Repo.one(
      from session in AuthSession,
        join: refresh in RefreshToken,
        on: refresh.session_id == session.id and refresh.id == session.jti,
        where:
          session.id == ^session_id and session.user_id == ^user_id and session.active == true and
            is_nil(session.revoked_at) and session.refresh_expires_at > ^now and
            session.idle_expires_at > ^now and refresh.id == ^token_id and
            refresh.token_hash == ^token_hash and is_nil(refresh.revoked_at) and
            is_nil(refresh.reused_at) and refresh.expires_at > ^now and
            refresh.idle_expires_at > ^now,
        lock: "FOR UPDATE",
        select: {session, refresh}
    )
  end
end
