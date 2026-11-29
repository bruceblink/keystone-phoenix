defmodule KeystonePhoenix.Repo.Migrations.RequireSeedAdminPasswordChange do
  use Ecto.Migration

  @moduledoc "Forces the built-in admin account to change its known seed password."

  @seed_password_hash "$2b$12$i2O9Z9n1EJlcgy/rhwWHXudPrdLqOcFKMQ/yMq3WcF2X4c7LxH8OC"

  def up do
    execute """
    UPDATE sys_user
    SET must_change_password = TRUE,
        update_time = CURRENT_TIMESTAMP
    WHERE username = 'admin'
      AND deleted = FALSE
      AND must_change_password = FALSE
      AND password = '#{@seed_password_hash}'
    """
  end

  # 成功改密后无法安全区分用户是否仍在使用默认密码，因此回滚不恢复该标记。
  def down, do: :ok
end
