defmodule KeystonePhoenix.Auth.Passkey.Challenge do
  @moduledoc """
  Stores only the SHA-256 digest of a WebAuthn challenge.
  Consumption is atomic and precedes verification, including failed verification.
  """

  use Ecto.Schema
  import Ecto.Query

  alias KeystonePhoenix.Repo

  @primary_key {:token_hash, :binary, autogenerate: false}
  schema "auth_passkey_challenges" do
    field :expires_at, :utc_datetime_usec
  end

  def issue(%Wax.Challenge{bytes: bytes, timeout: timeout} = challenge) do
    record = %__MODULE__{
      token_hash: :crypto.hash(:sha256, bytes),
      expires_at: DateTime.add(DateTime.utc_now(), timeout, :second)
    }

    case Repo.insert(record) do
      {:ok, _record} -> {:ok, id(challenge)}
      {:error, _changeset} -> {:error, :passkey_unavailable}
    end
  rescue
    _error -> {:error, :passkey_unavailable}
  end

  def consume(%{bytes: bytes}) when is_binary(bytes) and byte_size(bytes) == 32 do
    # An application transaction must not roll back challenge consumption.
    if Repo.in_transaction?() do
      {:error, :passkey_unavailable}
    else
      digest = :crypto.hash(:sha256, bytes)
      now = DateTime.utc_now()

      case Repo.delete_all(
             from c in __MODULE__, where: c.token_hash == ^digest and c.expires_at > ^now
           ) do
        {1, _} -> :ok
        _ -> {:error, :passkey_challenge_invalid}
      end
    end
  rescue
    _error -> {:error, :passkey_unavailable}
  end

  def consume(_retained), do: {:error, :passkey_challenge_invalid}

  def id(%{bytes: bytes}) when is_binary(bytes),
    do: Base.url_encode64(bytes, padding: false)

  def id(_retained), do: nil

  def purge_expired do
    now = DateTime.utc_now()
    {count, _} = Repo.delete_all(from c in __MODULE__, where: c.expires_at <= ^now)
    count
  end
end
