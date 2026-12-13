defmodule KeystonePhoenix.User do
  @moduledoc """
  Query boundary for system users.

  Passwords are hashed at write time and are never included in API maps.
  """

  import Ecto.Query

  alias KeystonePhoenix.Audit
  alias KeystonePhoenix.Params
  alias KeystonePhoenix.Auth.Session
  alias KeystonePhoenix.Department
  alias KeystonePhoenix.Post
  alias KeystonePhoenix.Authz
  alias KeystonePhoenix.Authz.{Principal, QueryScope}
  alias KeystonePhoenix.Pagination
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role
  alias KeystonePhoenix.User.Authorization
  alias KeystonePhoenix.User.Presentation
  alias KeystonePhoenix.User.Profile
  alias KeystonePhoenix.User.RoleChange
  alias KeystonePhoenix.User.RoleMembership
  alias KeystonePhoenix.User.SysUser

  @user_attrs [
    {"postId", :post_id},
    {"roleId", :role_id},
    {"deptId", :dept_id},
    {"username", :username},
    {"nickname", :nickname},
    {"email", :email},
    {"phoneNumber", :phone_number},
    {"sex", :sex},
    {"avatar", :avatar},
    {"status", :status},
    {"remark", :remark},
    {"password", :password}
  ]

  @spec list_users(map()) :: %{rows: list(), total: non_neg_integer()}
  def list_users(params \\ %{}) do
    params |> users_query() |> page_query(params)
  end

  @doc "Lists only users in the authenticated actor's data scope."
  @spec list_users(map(), map()) :: %{rows: list(), total: non_neg_integer()} | {:error, atom()}
  def list_users(params, actor) do
    QueryScope.read(fn ->
      subject = Principal.from_user(actor)
      params |> users_query() |> QueryScope.users(subject) |> page_query(params, subject)
    end)
  end

  @doc "Checks the exact export permission before each scoped page is read."
  def list_users_for_export(params, actor) when is_map(params) and is_map(actor) do
    with :ok <- Authz.authorize(actor, "user:export"),
         %{} = page <- list_users(params, actor),
         do: {:ok, page}
  end

  def list_users_for_export(_params, _actor), do: {:error, :authorization_required}

  defp users_query(params) do
    query =
      from u in SysUser,
        where: u.deleted == false,
        # 与 Native 用户列表和导出按 UUID 升序的顺序保持一致。
        order_by: [asc: u.user_id]

    query
    |> filter_uuid(:user_id, params["userId"] || params[:user_id])
    |> filter_contains(:username, params["username"] || params[:username])
    |> filter_contains(:nickname, params["displayName"] || params[:display_name])
    |> filter_contains(:phone_number, params["phoneNumber"] || params[:phone_number])
    |> filter_integer(:status, params["status"] || params[:status])
    |> filter_uuid(:dept_id, params["deptId"] || params[:dept_id])
  end

  @spec get_user(String.t()) :: {:ok, SysUser.t()} | {:error, :not_found}
  def get_user(id) do
    case Params.parse_uuid(id) do
      {:ok, id} ->
        case Repo.get_by(SysUser, user_id: id, deleted: false) do
          nil -> {:error, :not_found}
          user -> {:ok, user}
        end

      :error ->
        {:error, :not_found}
    end
  end

  @doc "Reads one active user within the current actor's data scope."
  def get_user(id, actor) when is_map(actor) do
    case Params.parse_uuid(id) do
      {:ok, id} ->
        query = from(u in SysUser, where: u.user_id == ^id and u.deleted == false)

        case query |> Authz.scope_query(actor) |> Repo.one() do
          nil -> {:error, :not_found}
          user -> {:ok, user}
        end

      :error ->
        {:error, :not_found}
    end
  end

  def get_user(_id, _actor), do: {:error, :not_found}

  @doc "Returns active users keyed by ID with one database query."
  @spec list_users_by_ids(list()) :: [SysUser.t()]
  def list_users_by_ids(ids), do: list_users_by_ids(ids, nil)

  @doc "Loads referenced users within the actor scope; nil is reserved for internal projections."
  def list_users_by_ids(ids, actor), do: referenced_users(ids, actor, &Authz.scope_query/2)

  @doc "Strict projection of referenced users for scoped lists."
  def list_users_by_ids_scoped(ids, actor), do: referenced_users(ids, actor, &QueryScope.users/2)

  defp referenced_users(ids, actor, scope) when is_list(ids) do
    ids = ids |> Enum.map(&parse_uuid/1) |> Enum.reject(&is_nil/1) |> Enum.uniq()

    if ids == [] do
      []
    else
      query = from(u in SysUser, where: u.deleted == false and u.user_id in ^ids)
      query = if is_nil(actor), do: query, else: scope.(query, actor)
      Repo.all(query)
    end
  end

  defp referenced_users(_ids, _actor, _scope), do: []

  @spec get_user_by_username(String.t()) :: {:ok, SysUser.t()} | {:error, :not_found}
  def get_user_by_username(username) when is_binary(username) do
    case Repo.get_by(SysUser, username: username, deleted: false) do
      nil -> {:error, :not_found}
      user -> {:ok, user}
    end
  end

  def get_user_by_username(_username), do: {:error, :not_found}

  @doc "Creates a local user and stores only a bcrypt password hash."
  @spec create_user(map(), keyword()) :: {:ok, SysUser.t()} | {:error, term()}
  def create_user(attrs, options)

  def create_user(attrs, options) when is_map(attrs) and is_list(options) do
    with {:ok, intent} <- RoleChange.parse(attrs, :create),
         :ok <- Authorization.authorize_create(attrs, options, intent) do
      do_create_user(attrs, Authorization.actor_id(options), intent)
    end
  end

  def create_user(_attrs, _options), do: {:error, :authorization_required}

  defp do_create_user(attrs, actor_id, intent) do
    attrs = normalize_attrs(attrs)

    with {:ok, attrs, role_ids} <- RoleChange.resolve(attrs, intent),
         :ok <- validate_relations(attrs) do
      %SysUser{}
      |> SysUser.create_changeset(attrs)
      |> Audit.put_actor(:creator_id, actor_id)
      |> RoleMembership.insert_user(role_ids)
    end
  end

  @doc "Updates editable user fields and revokes a disabled user's session."
  @spec update_user(String.t(), map(), keyword()) ::
          {:ok, SysUser.t()} | {:error, :not_found | Ecto.Changeset.t()}
  def update_user(id, attrs, options)

  def update_user(id, attrs, options) when is_map(attrs) and is_list(options) do
    with {:ok, intent} <- RoleChange.parse(attrs, :update),
         :ok <- Authorization.authorize_update(id, attrs, options, intent) do
      do_update_user(id, attrs, Authorization.actor_id(options), intent)
    end
  end

  def update_user(_id, _attrs, _options), do: {:error, :authorization_required}

  defp do_update_user(id, attrs, actor_id, intent \\ :preserve) when is_map(attrs) do
    with {:ok, user_id} <- Params.parse_uuid(id) do
      Session.with_user_lock(user_id, fn ->
        with %SysUser{} = user <-
               Repo.one(
                 from(user in SysUser,
                   where: user.user_id == ^user_id and user.deleted == false,
                   lock: "FOR UPDATE"
                 )
               ),
             {:ok, attrs, role_ids} <- RoleChange.resolve(normalize_attrs(attrs), intent),
             :ok <- validate_relations(attrs) do
          update_user_record(user, attrs, role_ids, actor_id)
        else
          nil -> {:error, :not_found}
          {:error, reason} -> {:error, reason}
        end
      end)
    else
      :error -> {:error, :not_found}
    end
  end

  defp update_user_record(user, attrs, role_ids, actor_id) do
    changeset = SysUser.update_changeset(user, attrs) |> Audit.put_actor(:updater_id, actor_id)
    changeset = bump_permission_version(changeset, user, role_ids)

    case RoleMembership.update_user_in_transaction(changeset, role_ids) do
      {:ok, updated} = result ->
        revoke_if_disabled(user, updated)
        result

      error ->
        error
    end
  end

  # 角色或启用状态变化会改变访问令牌的授权结果，必须递增主体版本。
  defp bump_permission_version(changeset, user, role_ids) do
    if role_ids != :preserve or Map.has_key?(changeset.changes, :role_id) or
         Map.has_key?(changeset.changes, :status) do
      Ecto.Changeset.put_change(changeset, :permission_version, user.permission_version + 1)
    else
      changeset
    end
  end

  @doc "Soft deletes users and prevents deleting the current or an administrator account."
  @spec delete_users(list(), keyword()) :: :ok | {:error, atom()}
  def delete_users(ids, options) when is_list(ids) and is_list(options) do
    with :ok <- Authorization.authorize_delete(ids, options) do
      do_delete_users(ids, Authorization.actor_id(options))
    end
  end

  def delete_users(_ids, _options), do: {:error, :authorization_required}

  defp do_delete_users(ids, actor_id) when is_list(ids) do
    ids = ids |> Enum.map(&parse_uuid/1) |> Enum.uniq()
    actor_id = parse_uuid(actor_id)

    if Enum.any?(ids, &is_nil/1) or is_nil(actor_id) or ids == [] do
      {:error, :invalid_ids}
    else
      case Repo.transaction(fn -> delete_users_in_transaction(ids, actor_id) end) do
        {:ok, :ok} -> :ok
        {:error, reason} -> {:error, reason}
      end
    end
  rescue
    _error in [Postgrex.Error, DBConnection.ConnectionError] -> {:error, :unavailable}
  end

  @doc "Replaces a user's password and invalidates the active refresh session."
  @spec reset_password(String.t(), map(), keyword()) ::
          {:ok, SysUser.t()} | {:error, :not_found | :unavailable | Ecto.Changeset.t()}
  def reset_password(id, attrs, options)

  def reset_password(id, attrs, options) when is_map(attrs) and is_list(options) do
    with :ok <- Authorization.authorize_target(id, options, "user:reset-password") do
      do_reset_password(id, attrs, Authorization.actor_id(options))
    end
  end

  def reset_password(_id, _attrs, _options), do: {:error, :authorization_required}

  defp do_reset_password(id, attrs, actor_id) when is_map(attrs) do
    with {:ok, user_id} <- Params.parse_uuid(id) do
      Session.update_account_and_revoke(user_id, fn ->
        with {:ok, user} <- get_user(user_id) do
          user
          |> SysUser.password_changeset(normalize_attrs(attrs))
          |> Audit.put_actor(:updater_id, actor_id)
          |> Repo.update()
        end
      end)
    else
      :error -> {:error, :not_found}
    end
  end

  @doc "Changes a user's enabled status and invalidates disabled sessions."
  @spec change_status(String.t(), term(), keyword()) ::
          {:ok, SysUser.t()} | {:error, :not_found | Ecto.Changeset.t()}
  def change_status(id, status, options)

  def change_status(id, status, options) when is_list(options) do
    update_user(id, %{"status" => status}, options)
  end

  def change_status(_id, _status, _options), do: {:error, :authorization_required}

  @doc "Reads the HTTP profile resource with the existing resource scope policy."
  defdelegate profile(id, options), to: Profile, as: :read

  def profile(_id), do: {:error, :authorization_required}

  @doc "Reads only the authenticated human session's own profile; no target parameter is accepted."
  defdelegate self_profile(options), to: Profile, as: :read_self

  @doc "Maps users with the department, role, post, and audit actor names used by the frontend."
  def user_maps(users) when is_list(users) do
    Presentation.user_maps(users)
  end

  def user_maps(_users), do: []

  def user_maps(users, actor) when is_list(users) and is_map(actor),
    do: Presentation.user_maps(users, actor)

  @doc "Maps one user with the related display names required by profile and login responses."
  def user_to_map_with_relations(user),
    do: Presentation.user_to_map_with_relations(user)

  def user_to_map_with_relations(user, actor),
    do: Presentation.user_to_map_with_relations(user, actor)

  @doc "Maps one user without loading related display names."
  def user_to_map(user), do: Presentation.user_to_map(user)

  @doc "Updates editable profile fields without allowing account privilege changes."
  @spec update_profile(String.t(), map(), keyword()) ::
          {:ok, SysUser.t()} | {:error, term()}
  def update_profile(id, attrs, options)

  def update_profile(id, attrs, options) when is_map(attrs) and is_list(options) do
    with :ok <- Authorization.authorize_self(id, options),
         :ok <- validate_profile_display_name(attrs) do
      do_update_profile(id, attrs, Authorization.actor_id(options))
    end
  end

  def update_profile(_id, _attrs, _options), do: {:error, :authorization_required}

  defp do_update_profile(id, attrs, actor_id) when is_map(attrs) do
    attrs =
      %{}
      # Native 个人资料使用 displayName；Phoenix 内部仍把展示名保存到 nickname。
      |> maybe_put(attrs, "nickname", ["nickName", "nickname", "displayName"])
      |> maybe_put(attrs, "phoneNumber", ["phoneNumber", "phone_number"])
      |> maybe_put(attrs, "email", ["email"])
      |> maybe_put(attrs, "sex", ["sex"])
      |> maybe_put(attrs, "avatar", ["avatar"])

    do_update_user(id, attrs, actor_id)
  end

  # Native 将缺失或纯空白展示名拒绝为参数错误；昵称别名按旧字段优先级读取。
  defp validate_profile_display_name(attrs) do
    source_key = Enum.find(["nickName", "nickname", "displayName"], &Map.has_key?(attrs, &1))

    case source_key && Map.get(attrs, source_key) do
      value when is_binary(value) ->
        if String.trim(value) == "", do: {:error, :display_name_required}, else: :ok

      _ ->
        {:error, :display_name_required}
    end
  end

  @doc "Changes a password after checking the current password or an authorized AAL2 step-up."
  @spec update_password(String.t(), map(), keyword()) :: {:ok, SysUser.t()} | {:error, term()}
  def update_password(id, attrs, options)

  def update_password(id, attrs, options) when is_map(attrs) and is_list(options) do
    with :ok <- Authorization.authorize_self(id, options) do
      do_update_password(id, attrs, Authorization.actor_id(options))
    end
  end

  def update_password(_id, _attrs, _options), do: {:error, :authorization_required}

  defp do_update_password(id, %{"password" => _} = attrs, actor_id),
    do: do_reset_password(id, attrs, actor_id)

  defp do_update_password(id, attrs, actor_id) when is_map(attrs),
    do: do_update_password_with_current(id, attrs, actor_id)

  defp do_update_password_with_current(id, attrs, actor_id) when is_map(attrs) do
    with {:ok, user_id} <- Params.parse_uuid(id),
         {:ok, old_password, new_password} <- password_inputs(attrs) do
      Session.update_account_and_revoke(user_id, fn ->
        with {:ok, user} <- get_user(user_id),
             true <- Bcrypt.verify_pass(old_password, user.password || ""),
             false <- Bcrypt.verify_pass(new_password, user.password || "") do
          SysUser.password_changeset(user, %{password: new_password})
          # 在更新密码的同一事务中解除首次改密状态。
          |> Ecto.Changeset.put_change(:must_change_password, false)
          |> Audit.put_actor(:updater_id, actor_id)
          |> Repo.update()
        else
          {:error, :not_found} -> {:error, :not_found}
          false -> {:error, :invalid_old_password}
          true -> {:error, :same_password}
        end
      end)
    else
      {:error, :invalid_password_input} -> {:error, invalid_changeset(%SysUser{}, :password)}
      :error -> {:error, :not_found}
    end
  end

  @doc "Updates an avatar URL supplied by the file service."
  @spec update_avatar(String.t(), String.t(), keyword()) ::
          {:ok, SysUser.t()} | {:error, term()}
  def update_avatar(id, avatar, options)

  def update_avatar(id, avatar, options) when is_list(options) do
    with :ok <- Authorization.authorize_self(id, options) do
      do_update_avatar(id, avatar, Authorization.actor_id(options))
    end
  end

  def update_avatar(_id, _avatar, _options), do: {:error, :authorization_required}

  defp do_update_avatar(id, avatar, actor_id) when is_binary(avatar) do
    # 单独更新头像要求地址非空，避免空输入覆盖当前头像。
    if String.trim(avatar) == "",
      do: {:error, :profile_avatar_required},
      else: do_update_user(id, %{"avatar" => avatar}, actor_id)
  end

  defp maybe_put(target, source, target_key, source_keys) do
    case Enum.find(source_keys, &Map.has_key?(source, &1)) do
      nil -> target
      source_key -> Map.put(target, target_key, Map.get(source, source_key))
    end
  end

  defp validate_relations(attrs) do
    with :ok <- validate_relation(attrs[:dept_id], &Department.get_dept/1, :dept_not_found),
         :ok <- validate_relation(attrs[:post_id], &Post.get_post/1, :post_not_found),
         :ok <- validate_relation(attrs[:role_id], &Role.get_role/1, :role_not_found) do
      :ok
    end
  end

  defp validate_relation(nil, _lookup, _error), do: :ok

  defp validate_relation(id, lookup, error) do
    case lookup.(id) do
      {:ok, _record} -> :ok
      {:error, :not_found} -> {:error, error}
    end
  end

  defp password_inputs(attrs) do
    old_password = attrs["oldPassword"] || attrs[:old_password]
    new_password = attrs["newPassword"] || attrs[:new_password]

    if is_binary(old_password) and is_binary(new_password) do
      {:ok, old_password, new_password}
    else
      {:error, :invalid_password_input}
    end
  end

  defp delete_users_in_transaction(ids, actor_id) do
    # 与登录和刷新保持相同锁序：先按 ID 获取账号锁，再锁定用户行。
    Enum.each(Enum.sort(ids), &Session.lock_user/1)

    users =
      Repo.all(
        from(user in SysUser,
          where: user.user_id in ^ids and user.deleted == false,
          order_by: user.user_id,
          lock: "FOR UPDATE"
        )
      )

    if length(users) != length(ids), do: Repo.rollback(:not_found)

    # 在第一次写入或撤销前，使用锁内重新读取的角色集合验证整个批次。
    if Enum.any?(users, &(&1.user_id == actor_id or RoleMembership.protected_admin?(&1))),
      do: Repo.rollback(:protected_user)

    Enum.each(users, fn user ->
      changeset = Ecto.Changeset.change(user, deleted: true)
      changeset = Audit.put_actor(changeset, :updater_id, actor_id)

      case Repo.update(changeset) do
        {:ok, _deleted} ->
          :ok = Session.revoke_account_in_transaction(user.user_id)

        {:error, _changeset} ->
          Repo.rollback(:update_failed)
      end
    end)

    :ok
  end

  defp revoke_if_disabled(%{status: 1}, %{status: status, user_id: user_id}) when status != 1 do
    Session.revoke_account_in_transaction(user_id)
  end

  defp revoke_if_disabled(_old_user, _updated_user), do: :ok

  defp normalize_attrs(attrs) when is_map(attrs) do
    Enum.reduce(@user_attrs, %{}, fn {json_key, atom_key}, normalized ->
      cond do
        Map.has_key?(attrs, json_key) ->
          Map.put(
            normalized,
            atom_key,
            normalize_relation_value(atom_key, Map.get(attrs, json_key))
          )

        Map.has_key?(attrs, atom_key) ->
          Map.put(
            normalized,
            atom_key,
            normalize_relation_value(atom_key, Map.get(attrs, atom_key))
          )

        true ->
          normalized
      end
    end)
  end

  defp normalize_relation_value(field, value) when field in [:dept_id, :post_id, :role_id] do
    case value do
      nil ->
        nil

      "" ->
        nil

      value when is_binary(value) ->
        case Params.parse_uuid(value) do
          {:ok, uuid} -> uuid
          :error -> value
        end

      value ->
        value
    end
  end

  defp normalize_relation_value(_field, value), do: value

  defp parse_uuid(value) do
    case Params.parse_uuid(value) do
      {:ok, uuid} -> uuid
      :error -> nil
    end
  end

  defp invalid_changeset(schema, field) do
    Ecto.Changeset.add_error(Ecto.Changeset.change(schema), field, "参数无效")
  end

  defp page_query(query, params, actor \\ nil) do
    paged = Pagination.page_rows(query, params, :user_id)

    %{paged | rows: Presentation.user_maps_scoped(paged.rows, actor)}
  end

  defp filter_integer(query, _field, nil), do: query
  defp filter_integer(query, _field, ""), do: query

  defp filter_integer(query, field, value) do
    value = to_string(value)

    if value == String.trim(value) do
      case Params.parse_integer(value) do
        {:ok, integer} -> where(query, [record], field(record, ^field) == ^integer)
        _ -> query
      end
    else
      query
    end
  end

  defp filter_uuid(query, _field, nil), do: query
  defp filter_uuid(query, _field, ""), do: query

  defp filter_uuid(query, field, value) do
    case Params.parse_uuid(value) do
      {:ok, uuid} -> where(query, [record], field(record, ^field) == ^uuid)
      :error -> query
    end
  end

  defp filter_contains(query, _field, nil), do: query
  defp filter_contains(query, _field, ""), do: query

  defp filter_contains(query, field, value) do
    value = "%#{String.trim(to_string(value))}%"
    where(query, [record], ilike(field(record, ^field), ^value))
  end
end
