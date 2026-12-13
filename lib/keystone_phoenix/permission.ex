defmodule KeystonePhoenix.Permission do
  @moduledoc "Menu permission and role data-scope checks for authenticated requests."

  import Ecto.Query

  alias KeystonePhoenix.Department.SysDept
  alias KeystonePhoenix.Authz.DataScope
  alias KeystonePhoenix.Authz.Principal
  alias KeystonePhoenix.Authz.PermissionCatalog
  alias KeystonePhoenix.Authz.SysPermission
  alias KeystonePhoenix.Authz.SysRolePermission
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.User.SysUser

  @doc "Checks whether a user has an exact menu permission."
  @spec allowed?(map(), String.t()) :: boolean()
  def allowed?(user, permission) when is_map(user) and is_binary(permission) do
    role_ids = role_ids(user)
    permission = String.trim(permission)

    if role_ids != [] and PermissionCatalog.registered?(permission) do
      Repo.exists?(
        from role_permission in SysRolePermission,
          join: permission_entry in SysPermission,
          on: permission_entry.permission_id == role_permission.permission_id,
          join: role in "sys_role",
          on: role.role_id == role_permission.role_id,
          where:
            role_permission.role_id in ^role_ids and role.deleted == false and role.status == 1 and
              permission_entry.status == 1 and permission_entry.deprecated == false and
              permission_entry.permission == ^permission
      )
    else
      false
    end
  rescue
    _error -> false
  end

  def allowed?(_user, _permission), do: false

  @doc "Returns a policy decision without collapsing storage failures into denial."
  @spec allowed_decision?(map(), String.t()) ::
          :allow | :deny | {:error, :authorization_unavailable}
  def allowed_decision?(user, permission) when is_map(user) and is_binary(permission) do
    role_ids = role_ids(user)
    permission = String.trim(permission)

    if role_ids != [] and PermissionCatalog.registered?(permission) do
      if Repo.exists?(
           from role_permission in SysRolePermission,
             join: permission_entry in SysPermission,
             on: permission_entry.permission_id == role_permission.permission_id,
             join: role in "sys_role",
             on: role.role_id == role_permission.role_id,
             where:
               role_permission.role_id in ^role_ids and role.deleted == false and role.status == 1 and
                 permission_entry.status == 1 and permission_entry.deprecated == false and
                 permission_entry.permission == ^permission
         ),
         do: :allow,
         else: :deny
    else
      :deny
    end
  rescue
    _error -> {:error, :authorization_unavailable}
  end

  def allowed_decision?(_user, _permission), do: :deny

  @doc "Checks whether a delegated role write may change permission metadata."
  def role_metadata_allowed?(user, attrs) when is_map(attrs) do
    admin?(user) or
      not has_any_key?(attrs, [
        "menuIds",
        "dataScope",
        "deptIdSet",
        :menu_ids,
        :data_scope,
        :dept_id_set
      ]) or allowed?(user, "role:manage")
  end

  def role_metadata_allowed?(_user, _attrs), do: false

  @doc "Checks whether a delegated menu write may change permission metadata."
  def menu_metadata_allowed?(user, attrs) when is_map(attrs) do
    admin?(user) or
      not has_any_key?(attrs, ["permission", :permission]) or
      allowed?(user, "menu:manage")
  end

  def menu_metadata_allowed?(_user, _attrs), do: false

  defp has_any_key?(attrs, keys), do: Enum.any?(keys, &Map.has_key?(attrs, &1))

  @doc "Returns whether the authenticated user is an administrator."
  @spec admin?(map()) :: boolean()
  # API Key 的 permission:manage 不得覆盖所属角色的数据范围。
  def admin?(%{permissions: permissions} = user) when is_list(permissions),
    do: Principal.admin?(user)

  def admin?(user),
    do: not Principal.api_key?(user) and allowed?(user, "permission:manage")

  @doc "Adds the current role's user data scope before counting or pagination."
  def scope_users(query, user) do
    scoped_users_query(query, user)
  end

  @doc "返回主体全部启用角色的数据范围，供资源入口按并集执行访问判断。"
  def active_data_scopes(user),
    do: Enum.map(active_roles(user), &DataScope.normalize(&1.data_scope))

  @doc "Adds the current role's data scope before returning departments."
  def scope_departments(query, user) do
    scoped_departments_query(query, user)
  end

  defp scoped_users_query(query, user) do
    roles = active_roles(user)

    cond do
      roles == [] -> where(query, false)
      Enum.any?(roles, &global_scope?/1) -> query
      true -> where(query, ^user_scope_dynamic(roles, user))
    end
  end

  defp scoped_departments_query(query, user) do
    roles = active_roles(user)

    cond do
      roles == [] -> where(query, false)
      Enum.any?(roles, &global_scope?/1) -> query
      true -> where(query, ^department_scope_dynamic(roles, user))
    end
  end

  @doc "Checks the existing user and a changed destination department at the write entrance."
  def user_update_allowed?(user, target_user_id, attrs),
    do: scope_decision(user, :user_update, {target_user_id, attrs}) == :ok

  @doc "Checks whether a department can be created under the actor's scope."
  def department_create_allowed?(user, parent_id),
    do: scope_decision(user, :dept_create, parent_id) == :ok

  @doc "Checks both the existing department and its requested new parent."
  def department_update_allowed?(user, target_id, parent_id),
    do: scope_decision(user, :dept_update, {target_id, parent_id}) == :ok

  @doc "Checks a department or user target against the user's role data scope."
  @spec data_scope_allowed?(map(), :dept | :user, term()) :: boolean()
  def data_scope_allowed?(user, kind, target) when kind in [:dept, :user],
    do: scope_decision(user, kind, target) == :ok

  @doc "Checks every user ID in a bulk operation against the current data scope."
  @spec data_scope_users_allowed?(map(), term()) :: boolean()
  def data_scope_users_allowed?(user, ids), do: scope_decision(user, :users, ids) == :ok

  @doc "保留目标、启用角色与部门树读取的故障分类，不把异常解释为明确拒绝。"
  def scope_decision(user, kind, target) do
    subject = Principal.from_user(user)

    cond do
      not Principal.roles_available?(subject) ->
        {:error, :authorization_unavailable}

      scope_check?(subject, kind, target) ->
        :ok

      true ->
        {:error, :data_scope_denied}
    end
  rescue
    _error -> {:error, :authorization_unavailable}
  end

  defp scope_check?(_user, :none, _target), do: true

  defp scope_check?(subject, :self, target) do
    with {:ok, subject_id} <- KeystonePhoenix.Params.parse_uuid(subject.subject_id),
         {:ok, target_id} <- KeystonePhoenix.Params.parse_uuid(target) do
      subject_id == target_id or
        Enum.any?(active_data_scopes(subject), &(&1 in ["ALL", "TENANT"]))
    else
      _ -> false
    end
  end

  defp scope_check?(user, :dept, target),
    do: check_scope(user, parse_uuid(target), nil)

  defp scope_check?(user, :user, target) do
    case parse_uuid(target) do
      nil ->
        false

      user_id ->
        # 成功读取后不存在的目标仍由领域入口返回 not_found。
        case Repo.get_by(SysUser, user_id: user_id, deleted: false) do
          nil -> true
          target -> check_scope(user, target.dept_id, target.user_id)
        end
    end
  end

  defp scope_check?(user, :users, ids) when is_binary(ids),
    do: scope_check?(user, :users, String.split(ids, ",", trim: true))

  defp scope_check?(user, :users, ids) when is_list(ids),
    do: ids != [] and Enum.all?(ids, &scope_check?(user, :user, &1))

  defp scope_check?(user, :user_update, {target, attrs}) when is_map(attrs) do
    with target_id when is_binary(target_id) <- parse_uuid(target) do
      case Repo.get_by(SysUser, user_id: target_id, deleted: false) do
        nil ->
          true

        target ->
          check_scope(user, target.dept_id, target.user_id) and
            destination_allowed?(user, target, attrs)
      end
    else
      _ -> false
    end
  end

  defp scope_check?(_user, :user_update, {_target, _attrs}), do: false

  defp scope_check?(user, :user_update, target),
    do: scope_check?(user, :user_update, {target, %{}})

  defp scope_check?(user, :dept_create, parent_id) do
    with {:ok, parent_id} <- optional_uuid(parent_id) do
      check_scope(user, parent_id, nil)
    else
      :error -> false
    end
  end

  defp scope_check?(user, :dept_update, {target_id, parent_id}) do
    with {:ok, target_id} <- required_uuid(target_id),
         {:ok, parent_id} <- optional_uuid(parent_id),
         true <- check_scope(user, target_id, nil),
         true <- is_nil(parent_id) or check_scope(user, parent_id, nil) do
      true
    else
      _ -> false
    end
  end

  defp scope_check?(user, :dept_update, target),
    do: scope_check?(user, :dept_update, {target, nil})

  defp scope_check?(_user, _kind, _target), do: false

  @doc "Checks whether an actor may assign the requested role during an import."
  @spec role_assignment_allowed?(map(), term()) :: boolean()
  def role_assignment_allowed?(actor, role_id) do
    cond do
      is_nil(parse_uuid(role_id)) -> true
      true -> allowed?(actor, "role:assign")
    end
  end

  defp destination_allowed?(user, target, attrs) do
    if Map.has_key?(attrs, "deptId") or Map.has_key?(attrs, :dept_id) do
      destination = parse_uuid(Map.get(attrs, "deptId", attrs[:dept_id]))
      destination == target.dept_id or check_scope(user, destination, nil)
    else
      true
    end
  end

  # 多角色主体按各角色范围取并集；任一 ALL/TENANT 角色都可以访问全域。
  defp active_roles(user) do
    ids = role_ids(user)

    from(role in SysRole,
      where: role.role_id in ^ids and role.deleted == false and role.status == 1
    )
    |> Repo.all()
  end

  defp global_scope?(%{data_scope: scope}), do: scope in ["ALL", "TENANT"]
  defp global_scope?(_role), do: false

  defp user_scope_dynamic(roles, user) do
    Enum.reduce(roles, dynamic([target], false), fn role, expression ->
      dynamic([target], ^expression or ^user_scope_predicate(role, user))
    end)
  end

  defp user_scope_predicate(%{data_scope: "CUSTOM", dept_id_set: ids}, _user) do
    dept_ids = parse_id_set(ids)
    dynamic([target], target.dept_id in ^dept_ids)
  end

  defp user_scope_predicate(%{data_scope: "DEPARTMENT"}, user) do
    dept_id = user_value(user, :dept_id, "deptId")

    if is_nil(dept_id),
      do: dynamic([target], false),
      else: dynamic([target], target.dept_id == ^dept_id)
  end

  defp user_scope_predicate(%{data_scope: "DEPARTMENT_AND_CHILDREN"}, user) do
    dept_ids = visible_department_ids(user)
    dynamic([target], target.dept_id in ^dept_ids)
  end

  defp user_scope_predicate(%{data_scope: "SELF"}, user) do
    user_id = user_value(user, :user_id, "userId")

    if is_nil(user_id),
      do: dynamic([target], false),
      else: dynamic([target], target.user_id == ^user_id)
  end

  defp user_scope_predicate(_role, _user), do: dynamic([target], false)

  defp department_scope_dynamic(roles, user) do
    Enum.reduce(roles, dynamic([target], false), fn role, expression ->
      dynamic([target], ^expression or ^department_scope_predicate(role, user))
    end)
  end

  defp department_scope_predicate(%{data_scope: "CUSTOM", dept_id_set: ids}, _user) do
    dept_ids = parse_id_set(ids)
    dynamic([target], target.dept_id in ^dept_ids)
  end

  defp department_scope_predicate(%{data_scope: scope}, user)
       when scope in ["DEPARTMENT", "SELF"] do
    dept_id = user_value(user, :dept_id, "deptId")

    if is_nil(dept_id),
      do: dynamic([target], false),
      else: dynamic([target], target.dept_id == ^dept_id)
  end

  defp department_scope_predicate(%{data_scope: "DEPARTMENT_AND_CHILDREN"}, user) do
    dept_ids = visible_department_ids(user)
    dynamic([target], target.dept_id in ^dept_ids)
  end

  defp department_scope_predicate(_role, _user), do: dynamic([target], false)

  defp visible_department_ids(user) do
    case parse_uuid(user_value(user, :dept_id, "deptId")) do
      nil ->
        []

      dept_id ->
        ancestor = to_string(dept_id)

        from(dept in SysDept,
          where:
            dept.deleted == false and
              (dept.dept_id == ^dept_id or
                 fragment("? = ANY(string_to_array(?, ','))", ^ancestor, dept.ancestors)),
          select: dept.dept_id
        )
        |> Repo.all()
    end
  end

  defp check_scope(user, target_dept_id, target_user_id) do
    active_roles(user)
    |> Enum.any?(&scope_matches?(&1, user, target_dept_id, target_user_id))
  end

  defp scope_matches?(%{data_scope: scope}, _user, _target_dept_id, _target_user_id)
       when scope in ["ALL", "TENANT"],
       do: true

  defp scope_matches?(
         %{data_scope: "CUSTOM", dept_id_set: dept_id_set},
         _user,
         target_dept_id,
         _target_user_id
       ) do
    target_dept_id != nil and target_dept_id in parse_id_set(dept_id_set)
  end

  defp scope_matches?(%{data_scope: "DEPARTMENT"}, user, target_dept_id, _target_user_id) do
    user_value(user, :dept_id, "deptId") == target_dept_id and target_dept_id != nil
  end

  defp scope_matches?(
         %{data_scope: "DEPARTMENT_AND_CHILDREN"},
         user,
         target_dept_id,
         _target_user_id
       ) do
    current_dept_id = user_value(user, :dept_id, "deptId")

    with current when is_binary(current) <- parse_uuid(current_dept_id),
         target when is_binary(target) <- parse_uuid(target_dept_id),
         %SysDept{ancestors: ancestors} <- Repo.get_by(SysDept, dept_id: target, deleted: false) do
      current == target or current in String.split(ancestors || "", ",", trim: true)
    else
      _ -> false
    end
  end

  defp scope_matches?(%{data_scope: "SELF"}, user, _target_dept_id, target_user_id) do
    user_value(user, :user_id, "userId") == target_user_id and target_user_id != nil
  end

  defp scope_matches?(_role, _user, _target_dept_id, _target_user_id), do: false

  defp parse_id_set(value) when is_binary(value) do
    value
    |> String.split(",", trim: true)
    |> Enum.map(&parse_uuid/1)
    |> Enum.reject(&is_nil/1)
  end

  defp parse_id_set(_value), do: []

  defp user_value(%Principal{} = subject, atom_key, string_key),
    do: user_value(Principal.to_user(subject), atom_key, string_key)

  defp user_value(user, atom_key, string_key) do
    Map.get(user, atom_key, Map.get(user, string_key))
  end

  defp role_ids(user) do
    user
    |> Principal.from_user()
    |> Principal.roles!()
    |> Enum.map(&parse_uuid/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp parse_uuid(value) do
    case KeystonePhoenix.Params.parse_uuid(value) do
      {:ok, uuid} -> uuid
      :error -> nil
    end
  end

  defp required_uuid(value) do
    case parse_uuid(value) do
      nil -> :error
      uuid -> {:ok, uuid}
    end
  end

  defp optional_uuid(value) when value in [nil, ""], do: {:ok, nil}
  defp optional_uuid(value), do: required_uuid(value)
end
