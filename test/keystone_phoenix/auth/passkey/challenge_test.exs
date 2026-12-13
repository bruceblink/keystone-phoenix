defmodule KeystonePhoenix.Auth.Passkey.ChallengeTest do
  use KeystonePhoenix.DataCase, async: false

  alias KeystonePhoenix.Auth.Passkey.{Ceremony, Challenge}

  import Ecto.Query

  test "challenge can be consumed only once" do
    challenge =
      Ceremony.registration_challenge("localhost", "http://localhost:4000",
        user_verification: "required",
        seconds: 120
      )

    {:ok, challenge_id} = Challenge.issue(challenge)
    retained = Ceremony.retain_challenge(challenge)

    assert challenge_id == Challenge.id(retained)
    assert :ok = Challenge.consume(retained)
    assert {:error, :passkey_challenge_invalid} = Challenge.consume(retained)
  end

  test "expired challenges are rejected and purged" do
    challenge =
      Ceremony.registration_challenge("localhost", "http://localhost:4000",
        user_verification: "required",
        seconds: 120
      )

    assert {:ok, _} = Challenge.issue(challenge)
    digest = :crypto.hash(:sha256, challenge.bytes)
    assert Repo.get!(Challenge, digest).token_hash == digest

    Repo.update_all(from(c in Challenge, where: c.token_hash == ^digest),
      set: [expires_at: DateTime.add(DateTime.utc_now(), -1, :second)]
    )

    assert {:error, :passkey_challenge_invalid} = Challenge.consume(challenge)
    assert Challenge.purge_expired() >= 1
    refute Repo.get(Challenge, digest)
  end
end
