defmodule KeystonePhoenix.Repo.Migrations.CreatePasskeyFoundation do
  use Ecto.Migration

  @moduledoc "创建 WebAuthn 账户、凭据和一次性挑战存储。"

  # Compatibility schema adapted from Ithibati 0.11.0 (MIT).
  # See docs/licenses/ithibati-MIT.txt for its original license.

  def up do
    create table(:auth_passkey_accounts, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :user_id, references(:sys_user, column: :user_id, type: :uuid, on_delete: :delete_all),
        null: false

      add :username, :string, size: 64, null: false
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:auth_passkey_accounts, [:user_id],
             name: :auth_passkey_accounts_user_id_unique
           )

    # Frozen PostgreSQL schema of Ithibati 0.11.0 migration version 5.
    # Already-applied migrations are not rerun. Fresh installs create the
    # identical tables without loading the retired dependency.
    create unique_index(:auth_passkey_accounts, [:username])

    owner = references(:auth_passkey_accounts, type: :binary_id, on_delete: :delete_all)

    create table(:auth_passkey_keys, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, owner, null: false
      add :key_id, :binary, null: false
      add :public_key, :binary, null: false
      add :label, :text
      add :last_used_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:auth_passkey_keys, [:key_id])
    create index(:auth_passkey_keys, [:user_id])

    # Preserve unused legacy tables and constraints; do not drop existing data.
    create table(:auth_passkey_recovery_codes, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, owner, null: false
      add :code_hash, :binary, null: false
      add :used_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:auth_passkey_recovery_codes, [:code_hash])
    create index(:auth_passkey_recovery_codes, [:user_id])

    create table(:auth_passkey_sessions, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, owner, null: false
      add :token_hash, :binary, null: false
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create unique_index(:auth_passkey_sessions, [:token_hash])
    create index(:auth_passkey_sessions, [:user_id])

    create table(:auth_passkey_bootstrap, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :user_id, references(:auth_passkey_accounts, type: :binary_id, on_delete: :nilify_all)
      add :claimed, :boolean, null: false, default: true
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:auth_passkey_bootstrap, [:claimed])

    create table(:auth_passkey_challenges, primary_key: false) do
      add :token_hash, :binary, primary_key: true, null: false
      add :expires_at, :utc_datetime_usec, null: false
    end

    create index(:auth_passkey_challenges, [:expires_at])

    create table(:auth_passkey_setup_codes, primary_key: false) do
      add :id, :integer, primary_key: true
      add :digest, :binary, null: false
      timestamps(type: :utc_datetime_usec)
    end
  end

  def down do
    drop_if_exists table(:auth_passkey_setup_codes)
    drop_if_exists table(:auth_passkey_challenges)
    drop_if_exists table(:auth_passkey_bootstrap)
    drop_if_exists table(:auth_passkey_sessions)
    drop_if_exists table(:auth_passkey_recovery_codes)
    drop_if_exists table(:auth_passkey_keys)
    drop_if_exists table(:auth_passkey_accounts)
  end
end
