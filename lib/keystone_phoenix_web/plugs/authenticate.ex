defmodule KeystonePhoenixWeb.Plugs.Authenticate do
  @moduledoc "Authenticates a Bearer access token and assigns the current user."

  import Plug.Conn

  alias KeystonePhoenix.Auth
  alias KeystonePhoenix.Authz
  alias KeystonePhoenix.Authz.Principal
  alias KeystonePhoenixWeb.ApiResponse

  def init(opts), do: opts

  def call(conn, opts) do
    case conn.assigns[:api_key_principal] do
      principal when is_map(principal) ->
        authorize_principal(conn, principal, opts)

      _ ->
        authenticate_bearer(conn, opts)
    end
  end

  defp authenticate_bearer(conn, opts) do
    with ["Bearer " <> token] <- get_req_header(conn, "authorization"),
         {:ok, user} <- Auth.authenticate_access_token(token) do
      case authorize(user, conn, opts) do
        :ok -> assign(conn, :current_user, user)
        # 跨过认证后被拒绝的操作仍应记录发起人，只有授权通过才设置 current_user。
        reason -> conn |> assign(:audit_actor, user) |> render_authentication_error(reason)
      end
    else
      reason -> render_authentication_error(conn, reason)
    end
  end

  # API Key 已在路由认证阶段建立服务主体；这里复用同一权限和数据范围判定。
  defp authorize_principal(conn, principal, opts) do
    case authorize(principal, conn, opts) do
      :ok -> assign(conn, :current_user, principal)
      reason -> render_authentication_error(conn, reason)
    end
  end

  defp render_authentication_error(conn, {:error, :forbidden}) do
    render_authentication_error(conn, {:error, :permission_denied})
  end

  defp render_authentication_error(conn, {:error, :permission_denied}) do
    conn
    |> put_status(:forbidden)
    |> Phoenix.Controller.json(ApiResponse.error(:permission_denied, "没有操作权限"))
    |> halt()
  end

  defp render_authentication_error(conn, {:error, :data_scope_denied}) do
    conn
    |> put_status(:forbidden)
    |> Phoenix.Controller.json(ApiResponse.error(:data_scope_denied, "没有数据权限"))
    |> halt()
  end

  defp render_authentication_error(conn, {:error, :authorization_unavailable}) do
    conn
    |> put_status(:service_unavailable)
    |> Phoenix.Controller.json(ApiResponse.error(:authorization_unavailable, "授权服务暂不可用"))
    |> halt()
  end

  defp render_authentication_error(conn, {:error, :invalid_user_ids}) do
    conn
    |> put_status(:unprocessable_entity)
    |> Phoenix.Controller.json(ApiResponse.error(:validation_failed, "用户编号无效"))
    |> halt()
  end

  defp render_authentication_error(conn, _reason) do
    conn
    |> put_status(:unauthorized)
    |> Phoenix.Controller.json(ApiResponse.error(:session_revoked, "登录状态已失效"))
    |> halt()
  end

  defp authorize(user, conn, opts) do
    permissions = Keyword.get(opts, :permissions, %{})
    scopes = Keyword.get(opts, :data_scope, %{})
    admin? = Keyword.get(opts, :admin, false)

    # 纯认证入口不依赖角色策略（例如退出登录）；需要授权时才解析角色。
    if not admin? and map_size(permissions) == 0 and map_size(scopes) == 0 do
      :ok
    else
      subject = Principal.from_user(user)

      with :ok <- roles_available(subject),
           :ok <- authorize_admin(subject, admin?),
           :ok <- authorize_permission(subject, conn, permissions),
           :ok <- validate_bulk_user_ids(conn, scopes),
           true <- data_scope_allowed?(subject, conn, scopes) do
        :ok
      else
        false -> {:error, :data_scope_denied}
        {:error, _reason} = error -> error
      end
    end
  end

  defp roles_available(subject) do
    if Principal.roles_available?(subject),
      do: :ok,
      else: {:error, :authorization_unavailable}
  end

  defp authorize_admin(_subject, false), do: :ok

  defp authorize_admin(subject, true) do
    if Principal.api_key?(subject),
      do: {:error, :forbidden},
      else: Authz.authorize(subject, "permission:manage")
  end

  defp authorize_permission(_subject, _conn, permissions) when map_size(permissions) == 0,
    do: :ok

  defp authorize_permission(subject, conn, permissions) do
    case Map.get(permissions, conn.private[:phoenix_action]) do
      permission when is_binary(permission) ->
        Authz.authorize(subject, permission)

      alternatives when is_list(alternatives) ->
        Enum.reduce_while(alternatives, {:error, :permission_denied}, fn
          permission, previous when is_binary(permission) ->
            case Authz.authorize(subject, permission) do
              :ok -> {:halt, :ok}
              {:error, :authorization_unavailable} = error -> {:cont, error}
              _ -> {:cont, previous}
            end

          _permission, previous ->
            {:cont, previous}
        end)

      _permission ->
        {:error, :permission_denied}
    end
  end

  defp validate_bulk_user_ids(conn, scopes) do
    if invalid_bulk_user_ids?(conn, scopes),
      do: {:error, :invalid_user_ids},
      else: :ok
  end

  # 先区分无效编号和越权目标；缺少参数时仍交由控制器处理。
  defp invalid_bulk_user_ids?(conn, scopes) do
    case Map.get(scopes, conn.private[:phoenix_action]) do
      {:users, key} ->
        case param(conn.params, key) do
          nil ->
            false

          value when is_binary(value) ->
            ids = String.split(value, ",")

            ids == [] or
              Enum.any?(ids, &(not KeystonePhoenix.Identity.canonical?(String.trim(&1))))

          _value ->
            true
        end

      _ ->
        false
    end
  end

  defp data_scope_allowed?(_user, _conn, scopes) when map_size(scopes) == 0, do: true

  defp data_scope_allowed?(user, conn, scopes) do
    case Map.get(scopes, conn.private[:phoenix_action]) do
      {:dept, key} ->
        Authz.scope_allowed?(user, :dept, param(conn.params, key), %{params: conn.params})

      {:user, key} ->
        Authz.scope_allowed?(user, :user, param(conn.params, key), %{params: conn.params})

      {:user_update, key} ->
        Authz.scope_allowed?(user, :user_update, param(conn.params, key), %{attrs: conn.params})

      {:users, key} ->
        # 缺少批量目标时交给控制器返回参数错误；存在目标时仍逐项检查数据范围。
        if Map.has_key?(conn.params, key) or Map.has_key?(conn.params, String.to_atom(key)) do
          ids = param(conn.params, key) |> String.split(",") |> Enum.map(&String.trim/1)
          Authz.scope_allowed?(user, :users, ids, %{params: conn.params})
        else
          true
        end

      nil ->
        true

      _scope ->
        false
    end
  end

  defp param(params, key), do: Map.get(params, key, Map.get(params, String.to_atom(key)))
end
