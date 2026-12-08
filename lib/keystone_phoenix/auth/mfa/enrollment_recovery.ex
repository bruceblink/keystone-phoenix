defmodule KeystonePhoenix.Auth.Mfa.EnrollmentRecovery do
  @moduledoc """
  MFA 登记成功后，在既有 ENROLL challenge 中记录服务端生成的版本变更证明。
  证明仅适用于当前用户、客户端、会话及精确版本，随 challenge 到期。
  """

  import Ecto.Query

  alias KeystonePhoenix.Auth.Mfa.Challenge
  alias KeystonePhoenix.Repo

  @doc "在登记事务内记录已消费的请求及实际递增后的权限版本。"
  def record!(%Challenge{purpose: "ENROLL"} = challenge, version, now) do
    receipt = receipt(challenge.user_id, challenge.session_id, challenge.client_id, version)

    challenge
    |> Ecto.Changeset.change(consumed_at: now, context_hash: receipt)
    |> Repo.update!()
  end

  @doc "只接受由登记事务产生的未过期、精确版本变更证明。"
  def allowed?(claims, session, user, now) do
    version = user.permission_version

    if claims["permission_version"] + 1 == version do
      receipt = receipt(user.user_id, session.id, session.client_id, version)

      Repo.exists?(
        from challenge in Challenge,
          where:
            challenge.purpose == "ENROLL" and challenge.user_id == ^user.user_id and
              challenge.session_id == ^session.id and challenge.client_id == ^session.client_id and
              not is_nil(challenge.consumed_at) and challenge.expires_at > ^now and
              challenge.context_hash == ^receipt
      )
    else
      false
    end
  end

  defp receipt(user_id, session_id, client_id, version) do
    value = {:mfa_enrollment_recovery_v1, user_id, session_id, client_id, version}
    :crypto.hash(:sha256, :erlang.term_to_binary(value)) |> Base.encode16(case: :lower)
  end
end
