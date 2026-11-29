defmodule KeystonePhoenix.Repo.Migrations.EnforceSeedAdminPasswordChange do
  use Ecto.Migration

  @moduledoc "Forces the canonical admin account through the initial password change flow."

  def up do
    execute """
    UPDATE sys_user AS user_row
    SET must_change_password = TRUE,
        update_time = CURRENT_TIMESTAMP
    FROM sys_role AS role_row
    WHERE user_row.username = 'admin'
      AND user_row.deleted = FALSE
      AND user_row.must_change_password = FALSE
      AND user_row.role_id = role_row.role_id
      AND role_row.role_key = 'admin'
      AND role_row.deleted = FALSE
    """
  end

  # 成功改密后无法安全区分用户是否仍在使用默认密码，因此回滚不恢复该标记。
  def down, do: :ok
end
