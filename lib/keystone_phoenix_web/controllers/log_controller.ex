defmodule KeystonePhoenixWeb.LogController do
  use KeystonePhoenixWeb, :controller

  plug KeystonePhoenixWeb.Plugs.Authenticate,
       [
         permissions: %{
           login_logs: "login-log:read",
           export_login_logs: "login-log:export",
           operation_logs: "operation-log:read",
           export_operation_logs: "operation-log:export"
         }
       ]
       when action in [
              :login_logs,
              :operation_logs,
              :export_login_logs,
              :export_operation_logs
            ]

  plug KeystonePhoenixWeb.Plugs.RequireResourceScope,
       [resource: :audit]
       when action in [
              :login_logs,
              :operation_logs,
              :export_login_logs,
              :export_operation_logs
            ]

  alias KeystonePhoenix.Excel
  alias KeystonePhoenix.Log
  alias KeystonePhoenixWeb.ApiResponse
  alias KeystonePhoenixWeb.ExcelResponse
  alias KeystonePhoenixWeb.NativeContract
  alias KeystonePhoenixWeb.NativeObservabilityContract
  alias KeystonePhoenixWeb.OperationAuditWorkbook

  @login_export_headers ["ID", "用户名", "ip地址", "登录地点", "操作系统", "浏览器", "状态", "描述", "登录时间"]

  @doc "Returns login audit records."
  def login_logs(conn, params) do
    query_params = params |> NativeContract.pagination_params() |> normalize_login_filters()

    case Log.list_login_logs(query_params, authorization: %{principal: conn.assigns.current_user}) do
      {:ok, page} ->
        json(conn, ApiResponse.ok(NativeObservabilityContract.login_logs_page(page, params)))

      {:error, reason} ->
        render_error(conn, reason)
    end
  end

  @doc "Returns operation audit records."
  def operation_logs(conn, params) do
    query_params = params |> NativeContract.pagination_params() |> normalize_operation_filters()

    case Log.list_operation_logs(query_params,
           authorization: %{principal: conn.assigns.current_user}
         ) do
      {:ok, page} ->
        json(conn, ApiResponse.ok(NativeObservabilityContract.operation_logs_page(page, params)))

      {:error, reason} ->
        render_error(conn, reason)
    end
  end

  @doc "Exports all login audit records matching the current filters."
  def export_login_logs(conn, params) do
    authorization = [authorization: %{principal: conn.assigns.current_user}]

    case Log.authorize_read(authorization, "login-log:export") do
      :ok ->
        case Excel.all_rows_result(
               export_fetcher(&Log.list_login_logs_for_export/2, authorization),
               params
             ) do
          {:ok, rows} ->
            ExcelResponse.send_xlsx(
              conn,
              "login-logs.xlsx",
              @login_export_headers,
              Enum.map(rows, &login_export_row/1)
            )

          {:error, reason} ->
            render_error(conn, reason)
        end

      {:error, reason} ->
        render_error(conn, reason)
    end
  end

  @doc "Exports all operation audit records matching the current filters."
  def export_operation_logs(conn, params) do
    authorization = [authorization: %{principal: conn.assigns.current_user}]

    case Log.authorize_read(authorization, "operation-log:export") do
      :ok ->
        case Excel.all_rows_result(
               export_fetcher(&Log.list_operation_logs_for_export/2, authorization),
               params
             ) do
          {:ok, rows} ->
            ExcelResponse.send_xlsx(
              conn,
              "operation-logs.xlsx",
              OperationAuditWorkbook.headers(),
              Enum.map(rows, &OperationAuditWorkbook.row/1)
            )

          {:error, reason} ->
            render_error(conn, reason)
        end

      {:error, reason} ->
        render_error(conn, reason)
    end
  end

  defp export_fetcher(fetcher, authorization) do
    fn params ->
      case fetcher.(params, authorization) do
        {:ok, page} -> {:ok, page}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp normalize_login_filters(params) do
    case Map.get(params, "status") do
      status when status in ["SUCCESS", "FAILURE", "LOGOUT", "REGISTER"] ->
        Map.put(
          params,
          "status",
          %{"SUCCESS" => 1, "FAILURE" => 0, "LOGOUT" => 2, "REGISTER" => 3}[status]
        )

      _ ->
        params
    end
  end

  defp normalize_operation_filters(params), do: params

  defp login_export_row(row) do
    [
      row["infoId"],
      row["username"],
      row["ipAddress"],
      row["loginLocation"],
      row["operationSystem"],
      row["browser"],
      login_status_label(row["status"]),
      row["msg"],
      row["loginTime"]
    ]
  end

  defp login_status_label(1), do: "登录成功"
  defp login_status_label(2), do: "退出成功"
  defp login_status_label(3), do: "注册"
  defp login_status_label(0), do: "登录失败"
  defp login_status_label(status), do: to_string(status || "")

  defp render_error(conn, :invalid_ids) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(ApiResponse.error(:validation_failed, "日志编号无效"))
  end

  defp render_error(conn, :not_found) do
    conn |> put_status(:not_found) |> json(ApiResponse.error(:resource_not_found, "找不到请求的日志"))
  end

  defp render_error(conn, :invalid_log) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(ApiResponse.error(:validation_failed, "日志参数无效"))
  end

  defp render_error(conn, :permission_denied) do
    conn |> put_status(:forbidden) |> json(ApiResponse.error(:permission_denied, "没有操作权限"))
  end

  defp render_error(conn, :data_scope_denied) do
    conn |> put_status(:forbidden) |> json(ApiResponse.error(:data_scope_denied, "没有数据权限"))
  end

  defp render_error(conn, %Ecto.Changeset{} = changeset) do
    errors = Ecto.Changeset.traverse_errors(changeset, fn {message, _opts} -> message end)

    conn
    |> put_status(:unprocessable_entity)
    |> json(ApiResponse.error(:validation_failed, "参数校验失败", errors))
  end
end
