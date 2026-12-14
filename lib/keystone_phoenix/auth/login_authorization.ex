defmodule KeystonePhoenix.Auth.LoginAuthorization do
  @moduledoc "计算登录角色与权限，并提供 LiveView 校验所需的最小身份字段。"

  alias KeystonePhoenix.Auth.AuthorizationSnapshot
  alias KeystonePhoenix.Menu.RoleAccess
  alias KeystonePhoenix.Role
  alias KeystonePhoenix.User
  alias KeystonePhoenix.User.RoleResolution

  @base_user_fields ~w(
    userId postId roleId deptId username nickname userType email phoneNumber sex avatar
    mustChangePassword status loginIp loginDate creatorId createTime updaterId updateTime remark
  )

  @doc "返回首选角色、当前角色编码和最新权限列表。"
  def role_permissions(user) do
    case role_permissions_result(user) do
      {:ok, permissions} -> permissions
      {:error, :authorization_unavailable} -> raise RoleResolution.UnavailableError
    end
  end

  @doc "Preserves policy storage failures instead of returning an empty permission set."
  def role_permissions_result(user) do
    role_ids = RoleResolution.resolve!(Map.take(user, [:user_id, :role_id]))
    role_key_map = role_key_map(role_ids)
    role_keys = role_keys(role_ids, role_key_map)
    preferred_role_key = preferred_role_key(user, role_ids, role_key_map, role_keys)

    {:ok, {preferred_role_key, role_keys, RoleAccess.permissions_for_role_ids(role_ids)}}
  rescue
    _error in [
      RoleResolution.UnavailableError,
      DBConnection.ConnectionError,
      DBConnection.OwnershipError,
      Postgrex.Error
    ] ->
      {:error, :authorization_unavailable}
  end

  @doc "Reads the complete login payload without hiding authorization or display read failures."
  def current_login_user_result(user) do
    with {:ok, {role_key, roles, permissions}} <- role_permissions_result(user),
         {:ok, detail} <- User.Presentation.scoped_detail(user, user) do
      {:ok,
       %{
         "userInfo" => detail,
         "roleKey" => role_key,
         "roles" => roles,
         "permissions" => permissions
       }}
    end
  end

  @doc "Prepares the login projection and optional LiveView authorization snapshot."
  def prepare_session(user, mode) when mode in [:api, :liveview] do
    with {:ok, payload} <- current_login_user_result(user),
         {:ok, context} <- prepare_context(payload, mode) do
      {:ok, Map.put(context, :current_user, payload)}
    end
  end

  defp prepare_context(_payload, :api), do: {:ok, %{}}

  defp prepare_context(payload, :liveview) do
    with {:ok, snapshot} <-
           AuthorizationSnapshot.read(payload["userInfo"], payload["permissions"]) do
      {:ok, %{auth_context: snapshot}}
    end
  end

  @doc "返回会话校验用身份字段，不读取岗位、部门和操作人名称。"
  def current_login_authorization(user) do
    case current_login_authorization_result(user) do
      {:ok, authorization} -> authorization
      {:error, :authorization_unavailable} -> raise RoleResolution.UnavailableError
    end
  end

  @doc "Returns the minimal login authorization payload with a structured failure."
  def current_login_authorization_result(user) do
    with {:ok, {_role_key, roles, permissions}} <- role_permissions_result(user) do
      user_info =
        user
        |> User.user_to_map()
        |> Map.take(@base_user_fields)
        |> Map.merge(%{"roles" => roles, "roleCodes" => roles})

      {:ok, %{"userInfo" => user_info, "permissions" => permissions}}
    end
  end

  defp role_keys(role_ids, role_map) do
    role_ids
    |> Enum.map(&Map.get(role_map, &1))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp preferred_role_key(user, role_ids, role_map, role_keys) do
    preferred_id = if user.role_id in role_ids, do: user.role_id, else: List.first(role_ids)
    Map.get(role_map, preferred_id, List.first(role_keys) || "")
  end

  defp role_key_map(role_ids),
    do: role_ids |> Role.list_roles_by_ids() |> Map.new(&{&1.role_id, &1.role_key})
end
