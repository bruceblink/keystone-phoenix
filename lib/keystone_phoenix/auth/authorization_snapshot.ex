defmodule KeystonePhoenix.Auth.AuthorizationSnapshot do
  @moduledoc "Shared initial and ongoing session authorization snapshot."

  alias KeystonePhoenix.Role
  alias KeystonePhoenix.User.RoleResolution

  @doc "A failed policy read is not a changed or empty authorization snapshot."
  def read(user, permissions) do
    {:ok,
     %{
       user: Map.take(user, ~w(userId roleId deptId)),
       roles: role_codes(user),
       permissions: Enum.sort(permissions),
       role_policies: role_contexts(user)
     }}
  rescue
    _error in [
      RoleResolution.UnavailableError,
      DBConnection.ConnectionError,
      DBConnection.OwnershipError,
      Postgrex.Error
    ] ->
      {:error, :authorization_unavailable}
  end

  # 关联表是多角色策略的来源；无关联记录时保留旧 role_id 的兼容语义。
  # 按 UUID 排序并保留缺失角色的 ID，使结果不受数据库返回顺序影响。
  defp role_contexts(user) do
    role_ids = RoleResolution.resolve!(Map.take(user, ~w(userId roleId)))

    policies =
      role_ids
      |> Role.list_roles_by_ids()
      |> Map.new(fn role ->
        {role.role_id, Map.take(role, [:role_key, :data_scope, :dept_id_set, :status, :deleted])}
      end)

    role_ids
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.map(&{&1, Map.get(policies, &1)})
  end

  # 角色关联变更可能不改变首选 role_id；保存完整角色编码集合，确保 LiveView
  # 的显式权限快照不会在角色集合变化后继续沿用。
  defp role_codes(user) when is_map(user) do
    user
    |> Map.get("roles", Map.get(user, "roleCodes", []))
    |> List.wrap()
    |> Enum.map(&to_string/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp role_codes(_user), do: []
end
