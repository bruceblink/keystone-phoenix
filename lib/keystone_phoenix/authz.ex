defmodule KeystonePhoenix.Authz do
  @moduledoc """
  Unified authorization decision point.

  Permission checks and data-scope checks are kept separate so HTTP, LiveView
  and domain callers can compose the same decision.  The first implementation
  delegates policy reads to `Authz.PolicyStore`, which adapts the existing RBAC
  tables without changing their schema.
  """

  import Ecto.Query, only: [where: 2]

  alias KeystonePhoenix.Authz.PolicyStore
  alias KeystonePhoenix.Authz.Principal
  alias KeystonePhoenix.Authz.PermissionCatalog
  alias KeystonePhoenix.Authz.ResourceScope

  @type denial ::
          {:error, :permission_denied}
          | {:error, :data_scope_denied}
          | {:error, :authorization_unavailable}

  @doc "Returns true when a subject has an exact permission string."
  @spec allowed?(map() | Principal.t(), String.t(), map()) :: boolean()
  def allowed?(principal, permission, context \\ %{})

  def allowed?(principal, permission, _context) when is_binary(permission) do
    subject = Principal.from_user(principal)

    cond do
      permission == "" or not Principal.roles_available?(subject) ->
        false

      is_list(subject.permissions) ->
        PermissionCatalog.registered?(permission) and permission in subject.permissions

      true ->
        PolicyStore.allowed?(subject, permission)
    end
  rescue
    _error -> false
  end

  def allowed?(_principal, _permission, _context), do: false

  @doc "Returns whether a principal has the catalog permission used for administration."
  # API Key scope 只授权具体接口，不授予人类管理员的全局数据范围。
  def admin?(principal) do
    not Principal.api_key?(principal) and allowed?(principal, "permission:manage")
  end

  @doc "Checks the resource-level data scope used by controller entry points."
  def resource_scope_allowed?(principal, resource, context \\ %{}) do
    ResourceScope.allowed?(principal, resource, context)
  end

  @doc "Applies the actor's data scope to an Ecto query."
  def scope_query(query, principal) do
    subject = principal |> Principal.from_user() |> Principal.to_user()
    PolicyStore.scope_query(query, subject)
  rescue
    _error -> where(query, false)
  end

  @doc "Applies the actor's data scope to a department query."
  def scope_departments(query, principal) do
    subject = principal |> Principal.from_user() |> Principal.to_user()
    PolicyStore.scope_departments(query, subject)
  rescue
    _error -> where(query, false)
  end

  @doc "Checks whether a role write may change permission metadata."
  def role_metadata_allowed?(principal, attrs),
    do: authorize_role_metadata(principal, attrs) == :ok

  @doc "Preserves role metadata denial and unavailable policy reads."
  def authorize_role_metadata(principal, attrs) do
    case PolicyStore.role_metadata_decision(principal, attrs) do
      :allow -> :ok
      :deny -> {:error, :permission_denied}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Checks whether a menu write may change permission metadata."
  def menu_metadata_allowed?(principal, attrs),
    do: authorize_menu_metadata(principal, attrs) == :ok

  @doc "Preserves menu metadata denial and unavailable policy reads."
  def authorize_menu_metadata(principal, attrs) do
    case PolicyStore.menu_metadata_decision(principal, attrs) do
      :allow -> :ok
      :deny -> {:error, :permission_denied}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Checks whether an actor may assign the requested role."
  def role_assignment_allowed?(principal, role_id) do
    PolicyStore.role_assignment_allowed?(
      Principal.to_user(Principal.from_user(principal)),
      role_id
    )
  rescue
    _error -> false
  end

  @doc """
  Checks a permission and, when present, the requested target scope.

  `resource` is passed through as the default target.  A scope can be supplied
  in `context` as `:scope`/`"scope"`, using the same tuples as the HTTP Plug:
  `{:dept, key}`, `{:user, key}`, `{:user_update, key}` or `{:users, key}`.
  """
  @spec authorize(map() | Principal.t(), String.t(), term(), map()) :: :ok | denial()
  def authorize(principal, permission, resource \\ nil, context \\ %{}) do
    subject = Principal.from_user(principal)

    decision =
      case PolicyStore.allowed_decision?(subject, permission) do
        :allow ->
          scope_decision(subject, resource, context)

        :deny ->
          {:error, :permission_denied}

        {:error, :authorization_unavailable} = error ->
          error
      end

    emit_decision(subject, permission, decision)
    decision
  rescue
    _error ->
      decision = {:error, :authorization_unavailable}
      emit_decision(Principal.from_user(principal), permission, decision)
      decision
  end

  @doc "Returns true when a subject may access a target in its data scope."
  @spec scope_allowed?(map() | Principal.t(), atom(), term(), map()) :: boolean()
  def scope_allowed?(principal, kind, target, context \\ %{}),
    do: authorize_scope(principal, kind, target, context) == :ok

  @doc "区分明确的数据范围拒绝与策略或目标读取不可用。"
  def authorize_scope(principal, kind, target, context \\ %{}) do
    subject = Principal.from_user(principal)
    target = scope_target(kind, target, context)
    PolicyStore.scope_decision(subject, kind, target)
  rescue
    _error -> {:error, :authorization_unavailable}
  end

  defp scope_decision(principal, resource, context) when is_map(context) do
    case context_value(context, :scope, nil) do
      nil ->
        :ok

      :none ->
        :ok

      {kind, key} when kind in [:dept, :user, :users, :user_update] ->
        authorize_scope(principal, kind, context_target(context, key, resource), context)

      kind when kind in [:dept, :user, :users, :user_update] ->
        authorize_scope(principal, kind, resource, context)

      _scope ->
        {:error, :data_scope_denied}
    end
  end

  defp scope_decision(_principal, _resource, _context), do: {:error, :data_scope_denied}

  defp scope_target(:user_update, target, context),
    do: {target, context_value(context, :attrs, %{})}

  defp scope_target(_kind, target, _context), do: target

  defp context_target(context, key, resource) do
    case context_value(context, :params, nil) do
      params when is_map(params) ->
        Map.get(params, key, Map.get(params, to_string(key), resource))

      _ ->
        context_value(context, key, resource)
    end
  end

  defp context_value(context, atom_key, default) do
    string_key = to_string(atom_key)
    Map.get(context, atom_key, Map.get(context, string_key, default))
  end

  # 授权检查只发出监控事件。HTTP 和 LiveView 审计点负责保存实际操作的结果。
  defp emit_decision(subject, permission, decision) do
    :telemetry.execute(
      [:keystone_phoenix, :authz, :decision],
      %{count: 1},
      %{
        outcome: decision_outcome(decision),
        permission: normalize_permission(permission),
        subject_id: subject.subject_id
      }
    )
  rescue
    _error -> :ok
  end

  defp decision_outcome(:ok), do: :allow
  defp decision_outcome({:error, reason}), do: reason
  defp decision_outcome(_decision), do: :unknown

  defp normalize_permission(permission) when is_binary(permission), do: String.trim(permission)
  defp normalize_permission(_permission), do: ""
end
