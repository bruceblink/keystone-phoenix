defmodule KeystonePhoenix.Auth.Passkey.Account do
  @moduledoc "WebAuthn account mapping; the existing UUID is the stable user handle."

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: false}
  @foreign_key_type :binary_id

  schema "auth_passkey_accounts" do
    field :username, :string
    field :user_id, :binary_id

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(account, attrs) do
    account
    |> cast(attrs, [:username, :user_id])
    |> update_change(:username, &(&1 |> String.trim() |> String.downcase()))
    |> validate_required([:username, :user_id])
    |> validate_format(:username, ~r/\A[a-z0-9_]{1,30}\z/)
    |> unique_constraint(:username, name: :auth_passkey_accounts_username_index)
    |> unique_constraint(:user_id, name: :auth_passkey_accounts_user_id_unique)
    |> foreign_key_constraint(:user_id)
  end
end
