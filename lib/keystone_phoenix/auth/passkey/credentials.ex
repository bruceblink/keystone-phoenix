defmodule KeystonePhoenix.Auth.Passkey.Credentials do
  @moduledoc "Database operations for verified WebAuthn credentials."

  import Ecto.Query

  alias KeystonePhoenix.Auth.Passkey.{Account, Credential}
  alias KeystonePhoenix.Repo

  def any?, do: Repo.exists?(Credential)

  def ids(%Account{id: account_id}) do
    Repo.all(from c in Credential, where: c.user_id == ^account_id, select: c.key_id)
  end

  def fetch(id) do
    if Credential.valid_key_id?(id) do
      case Repo.get_by(Credential, key_id: id) do
        %Credential{} = credential -> {:ok, credential}
        nil -> {:error, :invalid_credential}
      end
    else
      {:error, :invalid_credential}
    end
  rescue
    _error in [DBConnection.ConnectionError, DBConnection.OwnershipError, Postgrex.Error] ->
      {:error, :passkey_unavailable}
  end

  @doc "Only accepts attributes returned by successful registration verification."
  def add(%Account{id: account_id}, %{key_id: key_id, public_key: public_key}, label) do
    attrs = %{user_id: account_id, key_id: key_id, public_key: public_key, label: label}

    opts = if Repo.in_transaction?(), do: [mode: :savepoint], else: []

    case %Credential{} |> Credential.changeset(attrs) |> Repo.insert(opts) do
      {:ok, credential} -> {:ok, credential}
      {:error, _changeset} -> {:error, :invalid_credential}
    end
  rescue
    _error in [DBConnection.ConnectionError, DBConnection.OwnershipError, Postgrex.Error] ->
      {:error, :passkey_unavailable}
  end

  @doc "Only authenticate when the same verified key still belongs to the same account."
  def touch(%Credential{} = credential) do
    query =
      from c in Credential,
        join: a in Account,
        on: a.id == c.user_id,
        where:
          c.id == ^credential.id and c.user_id == ^credential.user_id and
            c.key_id == ^credential.key_id and c.public_key == ^credential.public_key,
        select: a

    case Repo.update_all(query, set: [last_used_at: DateTime.utc_now()]) do
      {1, [%Account{} = account]} -> {:ok, account}
      _ -> {:error, :invalid_credential}
    end
  rescue
    _error in [DBConnection.ConnectionError, DBConnection.OwnershipError, Postgrex.Error] ->
      {:error, :passkey_unavailable}
  end
end
