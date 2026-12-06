defmodule KeystonePhoenixWeb.Plugs.OperationLog do
  @moduledoc "在 HTTP 响应完成时记录已认证的业务操作。"

  import Plug.Conn

  alias KeystonePhoenix.Log.OperationEvent
  alias KeystonePhoenixWeb.ApiResponse
  alias KeystonePhoenixWeb.Router

  @resources %{
    KeystonePhoenixWeb.ApiKeyController => "api-key",
    KeystonePhoenixWeb.ConfigController => "config",
    KeystonePhoenixWeb.DepartmentController => "department",
    KeystonePhoenixWeb.JobController => "job",
    KeystonePhoenixWeb.MenuController => "menu",
    KeystonePhoenixWeb.NoticeController => "notice",
    KeystonePhoenixWeb.PostController => "post",
    KeystonePhoenixWeb.ProfileController => "profile",
    KeystonePhoenixWeb.RoleController => "role",
    KeystonePhoenixWeb.UserController => "user"
  }

  @actions %{
    create: "create",
    update: "update",
    delete: "delete",
    delete_single: "delete",
    export: "export",
    import: "import",
    change_status: "update-status",
    assign_users: "assign",
    assign_roles: "assign",
    revoke_users: "revoke",
    permissions: "grant",
    publish: "publish",
    reset_password: "reset-password",
    rotate: "rotate",
    run: "run",
    cancel: "cancel",
    update_password: "update-password",
    update_avatar: "update-avatar"
  }

  @bulk_id_key %{"job" => "jobIds", "notice" => "notice_ids", "role" => "ids", "user" => "ids"}
  @audit_methods ~w(POST PUT PATCH DELETE)

  def init(opts), do: opts

  # 常规读取无需安装响应回调。Excel 导出使用 GET，仍在审计点登记。
  def call(%{method: method} = conn, _opts) when method in @audit_methods,
    do: register_before_send(conn, &record/1)

  def call(%{method: "GET", path_info: ["api", "v1", _resource, "export"]} = conn, _opts),
    do: register_before_send(conn, &record/1)

  def call(conn, _opts), do: conn

  # 只支持明确登记的操作。登录、令牌刷新、通知已读和常规读取由各自入口处理。
  defp record(conn) do
    actor =
      conn.assigns[:current_user] || conn.assigns[:audit_actor] ||
        conn.assigns[:api_key_principal]

    with %{username: username} when is_binary(username) <- actor,
         {resource, action} <-
           operation(conn.private[:phoenix_controller], conn.private[:phoenix_action]),
         %{route: path} <-
           Phoenix.Router.route_info(Router, conn.method, conn.path_info, conn.host) do
      response = response_json(conn)
      target = targets(conn, actor, resource, action, response)

      OperationEvent.record(:http, actor, {resource, action}, target, outcome(conn, response),
        path: path,
        method: conn.method,
        ip: conn.remote_ip |> :inet.ntoa() |> to_string(),
        members:
          if(resource == "role" and action in ["assign", "revoke"], do: conn.params["userIds"])
      )
    end

    conn
  end

  defp operation(KeystonePhoenixWeb.ApiKeyController, :delete), do: {"api-key", "revoke"}
  defp operation(KeystonePhoenixWeb.AuthController, :set_mfa_policy), do: {"mfa", "update-policy"}

  defp operation(KeystonePhoenixWeb.AuthController, :verify_mfa_enrollment), do: {"mfa", "grant"}

  defp operation(KeystonePhoenixWeb.AuthController, :rotate_mfa_recovery_codes),
    do: {"mfa", "rotate"}

  defp operation(KeystonePhoenixWeb.FileController, action) when action in [:upload, :uploads],
    do: {"file", "upload"}

  defp operation(KeystonePhoenixWeb.LogController, :export_login_logs),
    do: {"login-log", "export"}

  defp operation(KeystonePhoenixWeb.LogController, :export_operation_logs),
    do: {"operation-log", "export"}

  defp operation(KeystonePhoenixWeb.MonitorController, :logout_online_user),
    do: {"online-session", "revoke-session"}

  defp operation(KeystonePhoenixWeb.DictionaryController, action) do
    case action do
      action when action in [:create_type, :create_data] -> {"dictionary", "create"}
      action when action in [:update_type, :update_data] -> {"dictionary", "update"}
      action when action in [:delete_type, :delete_data] -> {"dictionary", "delete"}
      _ -> nil
    end
  end

  defp operation(controller, action) do
    case {@resources[controller], @actions[action]} do
      {resource, action} when is_binary(resource) and is_binary(action) -> {resource, action}
      _ -> nil
    end
  end

  # 资源编号只取路由参数、指定的批量编号参数或成功响应的 data.id。
  defp targets(conn, actor, resource, action, response) do
    ids = Map.values(conn.path_params)

    response_id =
      case response do
        %{"data" => %{"id" => id}} -> id
        _ -> nil
      end

    cond do
      is_binary(response_id) -> response_id
      ids != [] -> ids
      resource in ["profile", "mfa"] -> Map.get(actor, :user_id)
      action == "delete" -> conn.params[@bulk_id_key[resource]]
      true -> nil
    end
  end

  defp response_json(conn) do
    with [content_type | _] <- get_resp_header(conn, "content-type"),
         true <- String.starts_with?(content_type, "application/json"),
         {:ok, %{} = body} <- Jason.decode(conn.resp_body || "") do
      body
    else
      _ -> %{}
    end
  end

  defp outcome(%{private: %{operation_audit_outcome: outcome}}, _response), do: outcome

  defp outcome(_conn, %{"success" => false, "error" => %{"code" => code}}) do
    if ApiResponse.valid_error_code?(code), do: code, else: "internal_error"
  end

  defp outcome(%{status: status}, _response) when status in 200..299, do: :ok
  defp outcome(%{status: status}, _response), do: "HTTP #{status}"
end
