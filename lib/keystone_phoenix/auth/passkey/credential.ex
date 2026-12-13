defmodule KeystonePhoenix.Auth.Passkey.Credential do
  @moduledoc "Existing Passkey credential row, compatible with the deployed binary key format."

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "auth_passkey_keys" do
    field :user_id, :binary_id
    field :key_id, :binary
    field :public_key, :binary
    field :label, :string
    field :last_used_at, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec)
  end

  @max_credential_id 1023

  def valid_key_id?(id),
    do: is_binary(id) and byte_size(id) in 1..@max_credential_id

  def changeset(credential, attrs) do
    credential
    |> cast(attrs, [:user_id, :key_id, :public_key, :label])
    |> validate_required([:user_id, :key_id, :public_key])
    |> validate_length(:key_id, max: @max_credential_id, count: :bytes)
    |> put_change(:label, label(Map.get(attrs, :label)))
    |> unique_constraint(:key_id, name: :auth_passkey_keys_key_id_index)
    |> foreign_key_constraint(:user_id)
  end

  defp label(value) when is_binary(value) do
    case value |> String.slice(0, 100) |> String.trim() do
      "" -> "Passkey"
      name -> name
    end
  end

  defp label(_value), do: "Passkey"
end
