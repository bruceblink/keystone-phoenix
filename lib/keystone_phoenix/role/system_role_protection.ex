defmodule KeystonePhoenix.Role.SystemRoleProtection do
  @moduledoc "系统管理员角色身份与常规元数据变更保护。"

  import Ecto.Query
  alias Ecto.Changeset
  alias KeystonePhoenix.{Identity, Params, Repo}
  alias KeystonePhoenix.Role.SysRole

  @doc "与种子数据使用同一稳定身份，兼容旧数据库中的 admin 编码。"
  def admin_id, do: Identity.v5(Identity.permission_namespace(), "system:role:admin")

  def admin?(%SysRole{role_id: role_id, role_key: role_key}),
    do: role_id == admin_id() or role_key == "admin"

  @doc "在角色写入事务内重新读取并锁定当前有效记录。"
  def lock_role!(id) do
    with {:ok, id} <- Params.parse_uuid(id),
         %SysRole{} = role <-
           Repo.one(
             from(role in SysRole,
               where: role.role_id == ^id and not role.deleted,
               lock: "FOR UPDATE"
             )
           ) do
      role
    else
      _ -> Repo.rollback(:not_found)
    end
  end

  def ensure_creatable!(changeset) do
    if Changeset.get_field(changeset, :role_key) == "admin",
      do: Repo.rollback(:protected_role_metadata)
  end

  @doc "禁止常规命令移除系统角色编码或停用管理员角色；允许恢复和普通字段修改。"
  def ensure_update_allowed!(%Changeset{valid?: true, data: %SysRole{} = role} = changeset) do
    key_changed? = Changeset.changed?(changeset, :role_key)
    next_key = Changeset.get_field(changeset, :role_key)

    disabling? =
      Changeset.changed?(changeset, :status) and Changeset.get_field(changeset, :status) == 0

    prohibited? =
      if admin?(role),
        do: (key_changed? and next_key != "admin") or disabling?,
        else: key_changed? and next_key == "admin"

    if prohibited?, do: Repo.rollback(:protected_role_metadata)
  end

  def ensure_update_allowed!(_changeset), do: :ok
end
