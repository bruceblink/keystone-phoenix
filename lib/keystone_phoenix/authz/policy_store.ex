defmodule KeystonePhoenix.Authz.PolicyStore do
  @moduledoc """
  Canonical policy store for role permissions and data-scope checks.

  Menu navigation is handled separately. API authorization reads only the
  normalized `sys_permission` and `sys_role_permission` relations.
  """

  import Ecto.Query

  alias KeystonePhoenix.Authz.SysPermission
  alias KeystonePhoenix.Authz.SysRolePermission
  alias KeystonePhoenix.Authz.PermissionCatalog
  alias KeystonePhoenix.Permission
  alias KeystonePhoenix.Authz.Principal
  alias KeystonePhoenix.Authz.PolicyCache
  alias KeystonePhoenix.Params
  alias KeystonePhoenix.Repo

  @doc "Applies the role data scope to a user query."
  def scope_query(query, principal), do: Permission.scope_users(query, principal)

  @doc "Applies the same role data scope to a department query."
  def scope_departments(query, principal), do: Permission.scope_departments(query, principal)

  @doc "Checks an exact permission string against the current policy tables."
  def allowed?(principal, permission) do
    case allowed_decision?(principal, permission) do
      :allow -> true
      _ -> false
    end
  end

  @doc "Returns an exact permission decision while preserving storage failures."
  def allowed_decision?(principal, permission) do
    subject = Principal.from_user(principal)

    cond do
      is_binary(permission) and not PermissionCatalog.registered?(permission) ->
        :deny

      not Principal.roles_available?(subject) ->
        {:error, :authorization_unavailable}

      is_list(subject.permissions) and is_binary(permission) ->
        if String.trim(permission) in subject.permissions, do: :allow, else: :deny

      is_list(subject.permissions) ->
        :deny

      true ->
        normalized_permission = String.trim(permission)
        role_ids = role_ids(subject)

        role_ids
        |> Enum.map(fn role_id ->
          PolicyCache.decision(role_id, normalized_permission, fn ->
            normalized_decision(role_id, normalized_permission)
          end)
        end)
        |> union_decision()
    end
  end

  @doc "Returns the target-scope decision without discarding storage failures."
  def scope_decision(principal, kind, target),
    do: Permission.scope_decision(principal, kind, target)

  def scope_allowed?(principal, kind, target),
    do: scope_decision(principal, kind, target) == :ok

  @doc "Checks whether a role write may change permission metadata."
  def role_metadata_allowed?(principal, attrs),
    do: role_metadata_decision(principal, attrs) == :allow

  @doc "Returns the role metadata decision without masking an unavailable policy read."
  def role_metadata_decision(principal, attrs) do
    metadata_decision(principal, attrs, "role:manage", [
      "menuIds",
      "permissions",
      "dataScope",
      "deptIdSet",
      :menu_ids,
      :permissions,
      :data_scope,
      :dept_id_set
    ])
  end

  @doc "Checks whether a menu write may change permission metadata."
  def menu_metadata_allowed?(principal, attrs),
    do: menu_metadata_decision(principal, attrs) == :allow

  @doc "Preserves unavailable policy reads when changing a menu permission binding."
  def menu_metadata_decision(principal, attrs) do
    metadata_decision(principal, attrs, "menu:manage", [
      "permission",
      "permissionKey",
      :permission,
      :permission_key
    ])
  end

  defp metadata_decision(principal, attrs, delegated_permission, protected_keys)
       when is_map(attrs) do
    subject = Principal.from_user(principal)

    cond do
      not Principal.roles_available?(subject) ->
        {:error, :authorization_unavailable}

      not has_any_key?(attrs, protected_keys) ->
        :allow

      true ->
        case metadata_admin_decision(subject) do
          :allow -> :allow
          decision -> union_decision([decision, allowed_decision?(subject, delegated_permission)])
        end
    end
  rescue
    _error -> {:error, :authorization_unavailable}
  end

  defp metadata_decision(_principal, _attrs, _permission, _keys), do: :deny

  # Preserve the legacy human administrator rule: atom-key permission snapshots
  # are authoritative; otherwise read the normalized role policy directly.
  defp metadata_admin_decision(subject) do
    cond do
      Principal.api_key?(subject) ->
        :deny

      is_list(Map.get(Principal.to_user(subject), :permissions)) ->
        if Principal.admin?(subject), do: :allow, else: :deny

      true ->
        Permission.allowed_decision?(subject, "permission:manage")
    end
  end

  @doc "Checks whether an actor may assign the requested role."
  def role_assignment_allowed?(principal, role_id),
    do: if(role_ids_present?(role_id), do: allowed?(principal, "role:assign"), else: true)

  defp role_ids_present?(values) when is_list(values), do: values != []
  defp role_ids_present?(value) when is_binary(value), do: String.trim(value) != ""
  defp role_ids_present?(nil), do: false
  defp role_ids_present?(_value), do: true

  defp parse_uuid(value) do
    case Params.parse_uuid(value) do
      {:ok, uuid} -> uuid
      :error -> nil
    end
  end

  defp role_ids(principal) do
    principal
    |> Principal.from_user()
    |> Principal.roles!()
    |> Enum.map(&parse_uuid/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp union_decision(decisions) do
    cond do
      :allow in decisions ->
        :allow

      Enum.any?(decisions, &match?({:error, :authorization_unavailable}, &1)) ->
        {:error, :authorization_unavailable}

      true ->
        :deny
    end
  end

  defp has_any_key?(attrs, keys) when is_map(attrs), do: Enum.any?(keys, &Map.has_key?(attrs, &1))

  defp normalized_decision(role_id, permission) do
    with {:ok, role_id} <- Params.parse_uuid(role_id),
         true <- is_binary(permission) and permission != "",
         permission_id when is_binary(permission_id) <- permission_id(permission) do
      if Repo.exists?(
           from role_permission in SysRolePermission,
             join: role in "sys_role",
             on: role.role_id == role_permission.role_id,
             where:
               role_permission.role_id == ^role_id and
                 role_permission.permission_id == ^permission_id and
                 role.deleted == false and role.status == 1
         ) do
        :allow
      else
        :deny
      end
    else
      _ -> :deny
    end
  rescue
    _error -> {:error, :authorization_unavailable}
  end

  defp permission_id(permission) do
    Repo.one(
      from entry in SysPermission,
        where:
          entry.permission == ^permission and entry.status == 1 and entry.deprecated == false,
        select: entry.permission_id
    )
  end
end
