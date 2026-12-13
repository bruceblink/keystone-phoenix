defmodule KeystonePhoenix.User.RoleResolution do
  @moduledoc """
  共享角色关联解析边界。仅成功读取的空关联或不需要查询持久用户的兼容主体
  可以使用旧角色字段。数据库故障不能被解释为空关联。
  """

  alias KeystonePhoenix.{Params, User.RoleMembership}

  defmodule UnavailableError do
    defexception message: "role membership storage unavailable"
  end

  @spec resolve(map()) :: {:ok, list()} | {:error, :authorization_unavailable}
  def resolve(%{__struct__: KeystonePhoenix.Authz.Principal, role_lookup: :ok, roles: roles}),
    do: {:ok, roles}

  def resolve(%{__struct__: KeystonePhoenix.Authz.Principal}),
    do: {:error, :authorization_unavailable}

  def resolve(user) when is_map(user) do
    case Params.parse_uuid(value(user, :user_id, "userId")) do
      {:ok, user_id} ->
        case RoleMembership.list_role_ids_for_user(user_id) do
          [] -> {:ok, legacy_roles(user)}
          ids -> {:ok, ids}
        end

      :error ->
        {:ok, legacy_roles(user)}
    end
  rescue
    _error -> {:error, :authorization_unavailable}
  end

  def resolve(_user), do: {:ok, []}

  @doc "旧列表型调用方遇到存储故障必须停止，不能把故障当作正常空列表。"
  def resolve!(user) do
    case resolve(user) do
      {:ok, ids} -> ids
      {:error, :authorization_unavailable} -> raise UnavailableError
    end
  end

  defp legacy_roles(user) do
    case value(user, :role_id, "roleId") do
      nil -> List.wrap(value(user, :roles, "roles"))
      role_id -> [role_id]
    end
  end

  defp value(user, atom_key, string_key) do
    case Map.get(user, atom_key) do
      nil -> Map.get(user, string_key)
      value -> value
    end
  end
end
