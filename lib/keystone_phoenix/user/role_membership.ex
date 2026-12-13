defmodule KeystonePhoenix.User.RoleMembership do
  @moduledoc "用户角色关联查询、事务写入及系统管理员角色保护。"

  import Ecto.Query

  alias KeystonePhoenix.Params
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role.{SysRole, SystemRoleProtection}
  alias KeystonePhoenix.User.SysUser
  alias KeystonePhoenix.User.SysUserRole

  @doc "把用户的角色关联替换为指定集合，并保留旧 role_id 兼容字段。"
  def replace_user_roles(user_ids, role_ids) when is_list(user_ids) and is_list(role_ids) do
    Repo.delete_all(from(membership in SysUserRole, where: membership.user_id in ^user_ids))

    if role_ids != [] and user_ids != [] do
      Repo.insert_all(
        SysUserRole,
        for(user_id <- user_ids, role_id <- role_ids, do: %{user_id: user_id, role_id: role_id}),
        on_conflict: :nothing
      )
    end

    :ok
  end

  def replace_user_roles(user_ids, role_id) when is_list(user_ids),
    do: replace_user_roles(user_ids, List.wrap(role_id))

  @doc "根据 Native roleCodes 解析启用角色；未知或停用角色整体失败。"
  def resolve_role_codes(codes) when is_list(codes) do
    codes =
      codes |> Enum.map(&String.trim(to_string(&1))) |> Enum.reject(&(&1 == "")) |> Enum.uniq()

    roles =
      from(role in SysRole,
        where: role.role_key in ^codes and role.deleted == false and role.status == 1
      )
      |> Repo.all()

    role_map = Map.new(roles, &{&1.role_key, &1.role_id})

    if map_size(role_map) == length(codes),
      do: {:ok, Enum.map(codes, &Map.fetch!(role_map, &1))},
      else: {:error, :role_codes_unsupported}
  end

  def resolve_role_codes(_codes), do: {:error, :role_codes_unsupported}

  @doc "在同一事务中创建用户并写入全部角色关联。"
  def insert_user(changeset, role_ids) do
    Repo.transaction(fn ->
      case Repo.insert(changeset) do
        {:ok, user} ->
          replace_user_roles([user.user_id], role_ids)
          user

        {:error, changeset} ->
          Repo.rollback(changeset)
      end
    end)
  end

  def insert_user(changeset),
    do: insert_user(changeset, List.wrap(Ecto.Changeset.get_field(changeset, :role_id)))

  @doc "在同一事务中更新用户并同步角色关联。"
  def update_user(changeset, role_ids \\ :preserve) do
    Repo.transaction(fn ->
      case update_user_in_transaction(changeset, role_ids) do
        {:ok, user} -> user
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc "在调用方持有用户行锁的事务中更新用户和角色关联。"
  def update_user_in_transaction(changeset, role_ids) do
    with :ok <- ensure_update_admin_retained(changeset.data.user_id, role_ids),
         {:ok, user} <- Repo.update(changeset) do
      if role_ids != :preserve, do: replace_user_roles([user.user_id], role_ids)
      {:ok, user}
    end
  end

  @doc "为用户追加目标角色，并把目标角色作为旧字段的首选角色。"
  def assign_user_roles(user_ids, role_id) when is_list(user_ids) do
    query = from(user in SysUser, where: user.deleted == false and user.user_id in ^user_ids)
    users = lock_users(query)
    affected_ids = Enum.map(users, & &1.user_id)

    if length(affected_ids) != length(Enum.uniq(user_ids)),
      do: Repo.rollback(:not_found)

    # 追加角色会重写首选字段；历史 admin 仅存在于旧字段时也不能丢失。
    Enum.each(users, fn user ->
      ensure_admin_retained!(user, [role_id | list_role_ids_for_user(user.user_id)])
    end)

    Repo.insert_all(SysUserRole, Enum.map(affected_ids, &%{user_id: &1, role_id: role_id}),
      on_conflict: :nothing
    )

    Repo.update_all(
      query,
      set: [role_id: role_id, update_time: DateTime.utc_now()],
      inc: [permission_version: 1]
    )
  end

  @doc "只移除目标角色关联，并选择剩余角色作为兼容字段。"
  def unassign_user_roles(user_ids, role_id) when is_list(user_ids) do
    query = from(user in SysUser, where: user.deleted == false and user.user_id in ^user_ids)
    users = lock_users(query)

    if length(users) != length(Enum.uniq(user_ids)),
      do: Repo.rollback(:not_found)

    # 先计算全部目标的变更并验证，再执行写入。无关联的撤销保持原状态。
    plans =
      Enum.flat_map(users, fn user ->
        current = list_role_ids_for_user(user.user_id)

        if role_id in current or role_id == user.role_id do
          remaining = Enum.reject(current, &(&1 == role_id))
          ensure_admin_retained!(user, remaining)
          [{user.user_id, remaining}]
        else
          []
        end
      end)

    Repo.delete_all(
      from(membership in SysUserRole,
        where: membership.user_id in ^user_ids and membership.role_id == ^role_id
      )
    )

    Enum.each(plans, fn {user_id, remaining} ->
      Repo.update_all(
        from(user in SysUser, where: user.user_id == ^user_id),
        set: [role_id: List.first(remaining), update_time: DateTime.utc_now()],
        inc: [permission_version: 1]
      )
    end)

    :ok
  end

  @doc "兼容旧接口：清除用户的全部角色关联，并清空 role_id。"
  def unassign_all_user_roles(user_ids) when is_list(user_ids) do
    query = from(user in SysUser, where: user.deleted == false and user.user_id in ^user_ids)
    users = lock_users(query)

    if length(users) != length(Enum.uniq(user_ids)),
      do: Repo.rollback(:not_found)

    Enum.each(users, &ensure_admin_retained!(&1, []))

    Repo.delete_all(from(membership in SysUserRole, where: membership.user_id in ^user_ids))

    Repo.update_all(query,
      set: [role_id: nil, update_time: DateTime.utc_now()],
      inc: [permission_version: 1]
    )

    :ok
  end

  @doc "在同一事务中更新兼容角色字段并镜像当前角色集合。"
  def update_user_roles(user_ids, role_id, expected_role_id \\ :any) when is_list(user_ids) do
    query = from(user in SysUser, where: user.deleted == false and user.user_id in ^user_ids)

    query =
      if expected_role_id == :any,
        do: query,
        else: where(query, [user], user.role_id == ^expected_role_id)

    users = lock_users(query)
    affected_ids = Enum.map(users, & &1.user_id)
    Enum.each(users, &ensure_admin_retained!(&1, List.wrap(role_id)))

    result =
      Repo.update_all(
        query,
        set: [role_id: role_id, update_time: DateTime.utc_now()],
        inc: [permission_version: 1]
      )

    replace_user_roles(affected_ids, role_id)
    result
  end

  # 角色关联写入先按 ID 锁定用户行，与批量删除的管理员检查串行化。
  defp lock_users(query) do
    Repo.all(from(user in query, order_by: user.user_id, lock: "FOR UPDATE"))
  end

  defp ensure_update_admin_retained(_user_id, :preserve), do: :ok

  defp ensure_update_admin_retained(user_id, role_ids) do
    case lock_users(from(user in SysUser, where: user.user_id == ^user_id and not user.deleted)) do
      [user] -> ensure_admin_retained(user, role_ids)
      [] -> {:error, :not_found}
    end
  end

  defp ensure_admin_retained!(user, role_ids) do
    case ensure_admin_retained(user, role_ids) do
      :ok -> :ok
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp ensure_admin_retained(user, role_ids) do
    if Enum.all?(protected_admin_role_ids(user), &(&1 in role_ids)),
      do: :ok,
      else: {:error, :protected_admin_membership}
  end

  @doc "按首选角色与全部真实关联的并集保护系统 admin 角色，不依赖角色启用状态。"
  def protected_admin?(%SysUser{} = user), do: protected_admin_role_ids(user) != []

  defp protected_admin_role_ids(%SysUser{user_id: user_id, role_id: role_id}) do
    member_roles =
      from(membership in SysUserRole,
        where: membership.user_id == ^user_id,
        select: membership.role_id
      )

    primary_role = List.wrap(role_id)
    admin_id = SystemRoleProtection.admin_id()

    Repo.all(
      from(role in SysRole,
        where:
          role.deleted == false and (role.role_key == "admin" or role.role_id == ^admin_id) and
            (role.role_id in ^primary_role or role.role_id in subquery(member_roles)),
        select: role.role_id
      )
    )
  end

  @doc "读取用户当前已保存的规范角色 ID，并按 ID 排序。"
  def list_role_ids_for_user(user_id) do
    case Params.parse_uuid(user_id) do
      {:ok, user_id} ->
        from(membership in SysUserRole,
          where: membership.user_id == ^user_id,
          order_by: membership.role_id,
          select: membership.role_id
        )
        |> Repo.all()

      :error ->
        []
    end
  end

  @doc "读取角色当前已保存的规范用户 ID，并按 ID 排序。"
  def list_user_ids_for_role(role_id) do
    case Params.parse_uuid(role_id) do
      {:ok, role_id} ->
        from(membership in SysUserRole,
          where: membership.role_id == ^role_id,
          order_by: membership.user_id,
          select: membership.user_id
        )
        |> Repo.all()

      :error ->
        []
    end
  end
end
