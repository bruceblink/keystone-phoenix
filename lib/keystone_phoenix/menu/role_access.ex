defmodule KeystonePhoenix.Menu.RoleAccess do
  @moduledoc "读取用户全部启用角色的菜单和权限并集。"

  import Ecto.Query

  alias KeystonePhoenix.Authz.SysPermission
  alias KeystonePhoenix.Authz.SysRolePermission
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.Role.SysRoleMenu
  alias KeystonePhoenix.User.RoleResolution

  @doc "返回当前用户可见的启用菜单记录，并按菜单顺序去重。"
  def menu_rows(user), do: unwrap!(menu_rows_result(user))

  @doc "保留正常空菜单与授权查询故障的区别。"
  def menu_rows_result(user), do: read_result(fn -> load_menu_rows(user) end)

  defp load_menu_rows(user) do
    role_ids = active_role_ids(user)

    if role_ids == [] do
      []
    else
      from(menu in KeystonePhoenix.Menu.SysMenu,
        join: role_menu in SysRoleMenu,
        on: role_menu.menu_id == menu.menu_id,
        where: menu.deleted == false and menu.status == 1 and role_menu.role_id in ^role_ids,
        order_by: [asc: menu.parent_id, asc: menu.menu_sort, asc: menu.menu_id],
        distinct: true
      )
      |> Repo.all()
    end
  end

  @doc "返回当前用户全部启用角色的按钮和路由权限并集。"
  def permissions(user), do: unwrap!(permissions_result(user))

  @doc "返回权限查询结果；存储故障不能变成空权限集合。"
  def permissions_result(user),
    do: read_result(fn -> user |> role_ids() |> permissions_for_role_ids() end)

  @doc "复用当前请求已读取的角色关联，在权限查询中同时检查角色和权限是否有效。"
  def permissions_for_role_ids([]), do: []

  def permissions_for_role_ids(role_ids) do
    from(role_permission in SysRolePermission,
      join: permission in SysPermission,
      on: permission.permission_id == role_permission.permission_id,
      join: role in SysRole,
      on: role.role_id == role_permission.role_id,
      where:
        role_permission.role_id in ^role_ids and role.status == 1 and role.deleted == false and
          permission.status == 1 and permission.deprecated == false,
      select: permission.permission,
      distinct: true,
      order_by: permission.permission
    )
    |> Repo.all()
  end

  # 迁移期间无关联记录的旧主体继续使用 role_id 或 roles 字段。
  defp active_role_ids(user) do
    user
    |> role_ids()
    |> active_role_ids_from_storage()
  end

  defp active_role_ids_from_storage([]), do: []

  defp active_role_ids_from_storage(role_ids) do
    from(role in SysRole,
      where: role.role_id in ^role_ids and role.deleted == false and role.status == 1,
      select: role.role_id
    )
    |> Repo.all()
  end

  defp role_ids(user) do
    user
    |> RoleResolution.resolve!()
    |> Enum.map(&parse_uuid/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp read_result(fun) do
    {:ok, fun.()}
  rescue
    _error in [
      RoleResolution.UnavailableError,
      DBConnection.ConnectionError,
      DBConnection.OwnershipError,
      Postgrex.Error
    ] ->
      {:error, :authorization_unavailable}
  end

  defp unwrap!({:ok, rows}), do: rows
  defp unwrap!({:error, :authorization_unavailable}), do: raise(RoleResolution.UnavailableError)

  defp parse_uuid(value) do
    case KeystonePhoenix.Params.parse_uuid(value) do
      {:ok, uuid} -> uuid
      :error -> nil
    end
  end
end
