defmodule KeystonePhoenixWeb.Live.AdminEvents.Audit do
  @moduledoc "LiveView event handlers for audit filters and Excel exports."

  import Phoenix.LiveView, only: [push_event: 3]
  import Phoenix.Component, only: [assign: 2]

  alias KeystonePhoenix.Excel
  alias KeystonePhoenix.Log
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback
  alias KeystonePhoenixWeb.Live.AdminPages.FilterNavigation
  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure
  alias KeystonePhoenixWeb.Live.AdminReadSupport
  alias KeystonePhoenixWeb.Live.AdminSupport, as: Support
  alias KeystonePhoenixWeb.Live.OperationAudit
  alias KeystonePhoenixWeb.OperationAuditWorkbook

  @login_headers ["ID", "用户名", "IP 地址", "登录地点", "操作系统", "浏览器", "状态", "说明", "登录时间"]

  def handle_event("filter-login-logs", params, socket) do
    if Support.authenticated_socket?(socket) do
      filter = %{
        "username" => String.trim(to_string(params["loginUsername"] || "")),
        "status" => String.trim(to_string(params["loginStatus"] || ""))
      }

      result =
        case AdminReadSupport.login_logs_page(socket, Map.put(login_query(filter), "pageNum", 1)) do
          {:ok, page} ->
            assign(socket,
              login_log_filter: filter,
              login_log_rows: page.rows,
              login_log_total: page.total,
              page_nums: Map.put(socket.assigns.page_nums, "login-logs", 1),
              log_feedback: nil
            )
            |> push_audit_patch("login", filter, 1)

          {:error, reason} ->
            socket
            |> ReadFailure.handle(:login_log_rows, :log_feedback, reason, "登录日志查询失败，请重试",
              login_log_filter: filter
            )
            |> maybe_push_audit_patch("login", filter, 1, reason)
        end

      {:noreply, result}
    else
      {:noreply, socket}
    end
  end

  def handle_event("reset-login-log-filter", _params, socket),
    do: handle_event("filter-login-logs", %{}, socket)

  def handle_event("paginate-login-logs", %{"page" => page}, socket),
    do: paginate_logs(socket, "login", page)

  def handle_event("filter-operation-logs", params, socket) do
    if Support.authenticated_socket?(socket) do
      filter = %{
        "actor" => String.trim(to_string(params["operationActor"] || "")),
        "action" => String.trim(to_string(params["operationAction"] || "")),
        "resource" => String.trim(to_string(params["operationResource"] || ""))
      }

      result =
        case AdminReadSupport.operation_logs_page(
               socket,
               Map.put(operation_query(filter), "pageNum", 1)
             ) do
          {:ok, page} ->
            assign(socket,
              operation_log_filter: filter,
              operation_log_rows: page.rows,
              operation_log_total: page.total,
              page_nums: Map.put(socket.assigns.page_nums, "operation-logs", 1),
              log_feedback: nil
            )
            |> push_audit_patch("operation", filter, 1)

          {:error, reason} ->
            socket
            |> ReadFailure.handle(:operation_log_rows, :log_feedback, reason, "操作审计查询失败，请重试",
              operation_log_filter: filter
            )
            |> maybe_push_audit_patch("operation", filter, 1, reason)
        end

      {:noreply, result}
    else
      {:noreply, socket}
    end
  end

  def handle_event("reset-operation-log-filter", _params, socket),
    do: handle_event("filter-operation-logs", %{}, socket)

  def handle_event("paginate-operation-logs", %{"page" => page}, socket),
    do: paginate_logs(socket, "operation", page)

  def handle_event("filter-dict-types", params, socket) do
    if Support.authenticated_socket?(socket) do
      keyword = String.trim(to_string(params["dictTypeKeyword"] || ""))

      # 普通读取失败保留上次条目页；授权失败同时清空类型和条目。
      case AdminReadSupport.dictionary_page(
             socket,
             socket.assigns.selected_dict_type,
             dict_page_params(socket, 1)
           ) do
        {:ok, dictionary} ->
          filtered_types = filter_dict_types(dictionary.types, keyword)

          selected_type =
            if Enum.any?(filtered_types, &(&1["dictType"] == socket.assigns.selected_dict_type)) do
              socket.assigns.selected_dict_type
            else
              List.first(filtered_types, %{})["dictType"] || ""
            end

          data_result =
            if selected_type == dictionary.selected do
              {:ok, dictionary.data}
            else
              AdminReadSupport.dictionary_data_page(
                socket,
                selected_type,
                dict_page_params(socket, 1)
              )
            end

          case data_result do
            {:ok, page} ->
              {:noreply,
               assign(socket,
                 dict_type_filter: %{"keyword" => keyword},
                 dict_type_rows: filtered_types,
                 dict_data_rows: page.items,
                 dict_data_total: page.total,
                 selected_dict_type: selected_type,
                 page_nums: Map.put(socket.assigns.page_nums, "dict-data", page.page),
                 page_sizes: Map.put(socket.assigns.page_sizes, "dict-data", page.size),
                 dict_feedback: nil
               )}

            {:error, reason} ->
              {:noreply,
               ReadFailure.handle(
                 socket,
                 :dict_type_rows,
                 :dict_feedback,
                 reason,
                 "字典条目筛选失败，请重试",
                 dict_type_filter: %{"keyword" => keyword},
                 dict_type_rows: filtered_types
               )}
          end

        {:error, reason} ->
          {:noreply,
           ReadFailure.handle(
             socket,
             :dict_type_rows,
             :dict_feedback,
             reason,
             "字典类型筛选失败，请重试",
             dict_type_filter: %{"keyword" => keyword}
           )}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("reset-dict-type-filter", _params, socket),
    do: handle_event("filter-dict-types", %{}, socket)

  def handle_event("export-login-logs", _params, socket), do: export_logs(socket, :login)
  def handle_event("export-operation-logs", _params, socket), do: export_logs(socket, :operation)

  # 过滤字典类型时同时匹配名称和编码，并在无匹配结果时清空当前条目选择。
  defp filter_dict_types(rows, keyword) do
    normalized = String.downcase(keyword)

    Enum.filter(rows, fn row ->
      normalized == "" or
        String.contains?(
          String.downcase("#{row["dictName"] || ""} #{row["dictType"] || ""}"),
          normalized
        )
    end)
  end

  defp export_logs(socket, kind) do
    # 导出依赖失败时保留原文，并标记为可重试的服务错误。
    permission = if kind == :login, do: "login-log:export", else: "operation-log:export"

    if Support.permission_socket?(socket, permission) do
      filters =
        if kind == :login,
          do: login_query(socket.assigns.login_log_filter),
          else: operation_query(socket.assigns.operation_log_filter)

      authorization = Support.authorization_options(socket)

      fetcher =
        if kind == :login,
          do: &Log.list_login_logs_for_export/2,
          else: &Log.list_operation_logs_for_export/2

      result =
        with {:ok, rows} <-
               Excel.all_rows_result(fn page -> fetcher.(page, authorization) end, filters) do
          {filename, headers, export_rows} = export_payload(kind, rows)

          with {:ok, binary} <- Excel.export(headers, export_rows, filename) do
            {:ok, {filename, binary}}
          end
        end

      [resource, "export"] = String.split(permission, ":")

      case OperationAudit.record(result, socket, {resource, "export"}) do
        {:ok, {filename, binary}} ->
          {:noreply,
           push_event(socket, "download-xlsx", %{
             filename: filename,
             content: Base.encode64(binary),
             content_type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
           })}

        {:error, reason} ->
          {:noreply,
           assign(
             socket,
             log_feedback: Feedback.error(:service_unavailable, "Excel 导出失败：#{inspect(reason)}")
           )}
      end
    else
      {:noreply, socket}
    end
  end

  defp export_payload(:login, rows),
    do: {"login-logs.xlsx", @login_headers, Enum.map(rows, &login_row/1)}

  defp export_payload(:operation, rows),
    do:
      {"operation-logs.xlsx", OperationAuditWorkbook.headers(),
       Enum.map(rows, &OperationAuditWorkbook.row/1)}

  defp login_row(row),
    do: [
      row["infoId"],
      row["username"],
      row["ipAddress"],
      row["loginLocation"],
      row["operationSystem"],
      row["browser"],
      row["statusStr"],
      row["msg"],
      row["loginTime"]
    ]

  @doc "将登录日志的页面筛选值转换为查询参数。"
  def login_query(%{"username" => username, "status" => status}) do
    %{"username" => username, "status" => normalize_login_status(status)}
  end

  defp operation_query(%{"actor" => actor, "action" => action, "resource" => resource}),
    do: %{"username" => actor, "action" => action, "requestModule" => resource}

  defp load_log_page(socket, "login", params),
    do: AdminReadSupport.login_logs_page(socket, params)

  defp load_log_page(socket, "operation", params),
    do: AdminReadSupport.operation_logs_page(socket, params)

  defp paginate_logs(socket, kind, page) do
    panel = if kind == "login", do: "login-logs", else: "operation-logs"

    case Integer.parse(to_string(page)) do
      {page_number, ""} when page_number > 0 ->
        query =
          if kind == "login",
            do: login_query(socket.assigns.login_log_filter),
            else: operation_query(socket.assigns.operation_log_filter)

        case load_log_page(socket, kind, Map.put(query, "pageNum", page_number)) do
          {:ok, page} ->
            row_key = if kind == "login", do: :login_log_rows, else: :operation_log_rows
            total_key = if kind == "login", do: :login_log_total, else: :operation_log_total

            {:noreply,
             socket
             |> assign([
               {row_key, page.rows},
               {total_key, page.total},
               page_nums: Map.put(socket.assigns.page_nums, panel, page_number),
               log_feedback: nil
             ])
             |> push_audit_patch(
               kind,
               if(kind == "login",
                 do: socket.assigns.login_log_filter,
                 else: socket.assigns.operation_log_filter
               ),
               page_number
             )}

          {:error, reason} ->
            rows_key = if kind == "login", do: :login_log_rows, else: :operation_log_rows

            {:noreply,
             socket
             |> ReadFailure.handle(rows_key, :log_feedback, reason, "日志分页读取失败，请重试")
             |> maybe_push_audit_patch(
               kind,
               if(kind == "login",
                 do: socket.assigns.login_log_filter,
                 else: socket.assigns.operation_log_filter
               ),
               page_number,
               reason
             )}
        end

      _ ->
        {:noreply, socket}
    end
  end

  defp normalize_login_status("SUCCESS"), do: 1
  defp normalize_login_status("FAILURE"), do: 0
  defp normalize_login_status("LOGOUT"), do: 2
  defp normalize_login_status("REGISTER"), do: 3
  defp normalize_login_status(value), do: value

  defp dict_page_params(socket, page) do
    %{
      "pageNum" => page,
      "pageSize" => get_in(socket.assigns, [:page_sizes, "dict-data"]) || 50
    }
  end

  defp maybe_push_audit_patch(socket, kind, filter, page, reason) do
    if ReadFailure.authorization_failure?(reason),
      do: socket,
      else: push_audit_patch(socket, kind, filter, page)
  end

  defp push_audit_patch(socket, "login", filter, page),
    do: Phoenix.LiveView.push_patch(socket, to: FilterNavigation.path("login-logs", filter, page))

  defp push_audit_patch(socket, "operation", filter, page),
    do:
      Phoenix.LiveView.push_patch(socket,
        to: FilterNavigation.path("operation-logs", filter, page)
      )
end
