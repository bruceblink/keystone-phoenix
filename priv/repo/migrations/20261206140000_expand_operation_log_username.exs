defmodule KeystonePhoenix.Repo.Migrations.ExpandOperationLogUsername do
  use Ecto.Migration

  # 审计用户名与 sys_user 的长度一致，旧应用仍可读取扩宽后的列。
  def change do
    execute("SET LOCAL lock_timeout = '5s'", "SET LOCAL lock_timeout = '5s'")

    execute(
      "ALTER TABLE sys_operation_log ALTER COLUMN username TYPE varchar(64)",
      "ALTER TABLE sys_operation_log ALTER COLUMN username TYPE varchar(32)"
    )
  end
end
