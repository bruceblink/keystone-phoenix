defmodule KeystonePhoenix.Repo.Migrations.AddForgeLabPermissions do
  use Ecto.Migration

  alias KeystonePhoenix.Authz.PermissionCatalog
  alias KeystonePhoenix.Identity

  @moduledoc "登记 ForgeLab 的读取、运行、付费和管理员权限。"

  def up do
    PermissionCatalog.entries()
    |> Enum.filter(&(&1.resource == "forgelab"))
    |> Enum.each(&insert_permission/1)
  end

  def down do
    raise "ForgeLab permission migration is irreversible"
  end

  defp insert_permission(entry) do
    repo().query!(
      """
      INSERT INTO sys_permission
        (permission_id, permission, resource, domain, action, description, risk,
         deprecated, status, version, create_time, update_time)
      VALUES ($1::uuid, $2, $3, $4, $5, $6, $7, $8, 1, 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
      ON CONFLICT (permission_id) DO UPDATE SET
        permission = EXCLUDED.permission,
        resource = EXCLUDED.resource,
        domain = EXCLUDED.domain,
        action = EXCLUDED.action,
        description = EXCLUDED.description,
        risk = EXCLUDED.risk,
        deprecated = EXCLUDED.deprecated,
        status = EXCLUDED.status,
        version = EXCLUDED.version,
        update_time = CURRENT_TIMESTAMP
      """,
      [
        entry.permission |> Identity.permission_id() |> Ecto.UUID.dump!(),
        entry.permission,
        entry.resource,
        entry.domain,
        entry.action,
        entry.description,
        Atom.to_string(entry.risk),
        entry.deprecated
      ]
    )
  end
end
