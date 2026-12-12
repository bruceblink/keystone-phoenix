defmodule KeystonePhoenixWeb.Live.AdminEvents.System do
  @moduledoc "LiveView event handlers for the system domain."

  import Phoenix.Component, only: [assign: 2]
  alias KeystonePhoenix.Dictionary
  alias KeystonePhoenixWeb.Live.OperationAudit
  alias KeystonePhoenixWeb.Live.AdminEvents.Audit, as: AuditEvents
  alias KeystonePhoenixWeb.Live.AdminEvents.Notices
  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure
  alias KeystonePhoenixWeb.Live.AdminReadSupport
  alias KeystonePhoenixWeb.Live.AdminEvents.ResourceDetails
  alias KeystonePhoenixWeb.Live.AdminSupport, as: Support

  @notice_events ~w(refresh-notices filter-notices reset-notice-filter edit-notice new-notice cancel-notice save-notice toggle-notice-status publish-notice toggle-notice-selection toggle-all-notice-selection paginate-notices delete-notices delete-notice)

  def handle_event(event, params, socket) when event in @notice_events,
    do: Notices.handle_event(event, params, socket)

  def handle_event("refresh-dicts", _params, socket) do
    if Support.authenticated_socket?(socket) do
      case AdminReadSupport.dictionary_page(
             socket,
             socket.assigns.selected_dict_type,
             dict_page_params(socket, 1)
           ) do
        {:ok, dictionary} ->
          {:noreply,
           assign(socket,
             dict_type_rows: dictionary.types,
             dict_data_rows: dictionary.data.items,
             dict_data_total: dictionary.data.total,
             page_nums: Map.put(socket.assigns.page_nums, "dict-data", 1),
             selected_dict_type: dictionary.selected,
             dict_type_form: Support.empty_dict_type_form(),
             dict_data_form: Support.empty_dict_data_form(),
             dict_feedback: nil,
             active_modal: nil
           )}

        {:error, reason} ->
          {:noreply, dictionary_read_failure(socket, reason, "字典数据刷新失败，请重试")}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("select-dict-type", %{"dict-type" => dict_type}, socket) do
    if Support.authenticated_socket?(socket) and is_binary(dict_type) and dict_type != "" and
         Enum.any?(socket.assigns[:dict_type_rows] || [], &(&1["dictType"] == dict_type)) do
      case AdminReadSupport.dictionary_data_page(
             socket,
             dict_type,
             dict_page_params(socket, 1, %{"keyword" => ""})
           ) do
        {:ok, page} ->
          {:noreply,
           assign(socket,
             selected_dict_type: dict_type,
             dict_data_rows: page.items,
             dict_data_total: page.total,
             dict_data_filter: %{"keyword" => ""},
             dict_data_form: Support.empty_dict_data_form(dict_type),
             page_nums: Map.put(socket.assigns.page_nums, "dict-data", 1),
             dict_feedback: nil,
             active_modal: nil
           )}

        {:error, reason} ->
          {:noreply, dictionary_read_failure(socket, reason, "字典条目读取失败，请重试")}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("filter-dict-data", params, socket) do
    if Support.authenticated_socket?(socket) and socket.assigns.selected_dict_type != "" do
      filter = %{"keyword" => String.trim(to_string(params["dictDataKeyword"] || ""))}

      case AdminReadSupport.dictionary_data_page(
             socket,
             socket.assigns.selected_dict_type,
             dict_page_params(socket, 1, filter)
           ) do
        {:ok, page} ->
          {:noreply,
           assign(socket,
             dict_data_filter: filter,
             dict_data_rows: page.items,
             dict_data_total: page.total,
             page_nums: Map.put(socket.assigns.page_nums, "dict-data", 1),
             page_sizes: Map.put(socket.assigns.page_sizes, "dict-data", page.size),
             dict_feedback: nil
           )}

        {:error, reason} ->
          {:noreply, dictionary_read_failure(socket, reason, "字典条目筛选失败，请重试")}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("reset-dict-data-filter", _params, socket),
    do: handle_event("filter-dict-data", %{}, socket)

  def handle_event("paginate-dict-data", %{"page" => page}, socket) do
    case Integer.parse(to_string(page)) do
      {page, ""} when page > 0 and socket.assigns.selected_dict_type != "" ->
        case AdminReadSupport.dictionary_data_page(
               socket,
               socket.assigns.selected_dict_type,
               dict_page_params(socket, page, socket.assigns[:dict_data_filter] || %{})
             ) do
          {:ok, result} ->
            {:noreply,
             assign(socket,
               dict_data_rows: result.items,
               dict_data_total: result.total,
               page_nums: Map.put(socket.assigns.page_nums, "dict-data", result.page),
               page_sizes: Map.put(socket.assigns.page_sizes, "dict-data", result.size),
               dict_feedback: nil
             )}

          {:error, reason} ->
            {:noreply, dictionary_read_failure(socket, reason, "字典条目读取失败，请重试")}
        end

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("new-dict-type", _params, socket) do
    if Support.permission_socket?(socket, "dictionary:create") do
      {:noreply,
       assign(socket,
         dict_type_form: Support.empty_dict_type_form(),
         dict_feedback: nil,
         active_modal: "dict-type"
       )}
    else
      {:noreply, socket}
    end
  end

  def handle_event("edit-dict-type", %{"dict-id" => dict_id}, socket) do
    if Support.permission_socket?(socket, "dictionary:update") do
      case ResourceDetails.read(socket, :dict_type, dict_id) do
        {:error, reason} ->
          {:noreply, ResourceDetails.reject(socket, :dict_type, dict_id, reason)}

        {:ok, dict_type} ->
          {:noreply,
           assign(socket,
             dict_type_form: Map.merge(Support.empty_dict_type_form(), dict_type),
             dict_feedback: nil,
             active_modal: "dict-type"
           )}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("save-dict-type", params, socket) do
    if Support.permission_socket?(socket, "dictionary:create") or
         Support.permission_socket?(socket, "dictionary:update") do
      dict_id = String.trim(params["dictId"] || "")

      result =
        if dict_id == "",
          do: Dictionary.create_dict_type(params, authorization: self_authorization(socket)),
          else:
            Dictionary.update_dict_type(dict_id, params,
              authorization: self_authorization(socket)
            )

      operation = if dict_id == "", do: {"dictionary", "create"}, else: {"dictionary", "update"}

      case OperationAudit.record(result, socket, operation, dict_id) do
        {:ok, _dict_type} ->
          # 类型写入后重新读取当前条目页，避免旧的全量读取覆盖分页结果。
          case AdminReadSupport.dictionary_page(
                 socket,
                 socket.assigns.selected_dict_type,
                 dict_page_params(socket, 1)
               ) do
            {:ok, dictionary} ->
              {:noreply,
               assign(socket,
                 dict_type_rows: dictionary.types,
                 dict_data_rows: dictionary.data.items,
                 dict_data_total: dictionary.data.total,
                 page_nums: Map.put(socket.assigns.page_nums, "dict-data", 1),
                 page_sizes:
                   Map.put(socket.assigns.page_sizes, "dict-data", dictionary.data.size),
                 selected_dict_type: dictionary.selected,
                 dict_type_form: Support.empty_dict_type_form(),
                 active_modal: nil,
                 dict_feedback: if(dict_id == "", do: "字典类型已创建", else: "字典类型已更新")
               )}

            {:error, reason} ->
              {:noreply,
               dictionary_read_failure(socket, reason, "字典类型已保存，但列表刷新失败，请重试", active_modal: nil)}
          end

        error ->
          {:noreply, assign(socket, dict_feedback: Support.form_error(error))}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("delete-dict-type", %{"dict-id" => dict_id}, socket) do
    if Support.permission_socket?(socket, "dictionary:delete") do
      result = Dictionary.delete_dict_type(dict_id, authorization: self_authorization(socket))

      case OperationAudit.record(result, socket, {"dictionary", "delete"}, dict_id) do
        :ok ->
          case AdminReadSupport.dictionary_page(socket, "", dict_page_params(socket, 1)) do
            {:ok, dictionary} ->
              {:noreply,
               assign(socket,
                 dict_type_rows: dictionary.types,
                 dict_data_rows: dictionary.data.items,
                 dict_data_total: dictionary.data.total,
                 page_nums: Map.put(socket.assigns.page_nums, "dict-data", 1),
                 page_sizes:
                   Map.put(socket.assigns.page_sizes, "dict-data", dictionary.data.size),
                 selected_dict_type: dictionary.selected,
                 dict_type_form: Support.empty_dict_type_form(),
                 active_modal: nil,
                 dict_feedback: "字典类型已删除"
               )}

            {:error, reason} ->
              {:noreply,
               dictionary_read_failure(socket, reason, "字典类型已删除，但列表刷新失败，请重试", active_modal: nil)}
          end

        error ->
          {:noreply, assign(socket, dict_feedback: Support.form_error(error))}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("new-dict-data", _params, socket) do
    if Support.permission_socket?(socket, "dictionary:create") do
      {:noreply,
       assign(socket,
         dict_data_form: Support.empty_dict_data_form(socket.assigns.selected_dict_type),
         dict_feedback: nil,
         active_modal: "dict-data"
       )}
    else
      {:noreply, socket}
    end
  end

  def handle_event("edit-dict-data", %{"dict-code" => dict_code}, socket) do
    if Support.permission_socket?(socket, "dictionary:update") do
      case ResourceDetails.read(socket, :dict_data, dict_code) do
        {:error, reason} ->
          {:noreply, ResourceDetails.reject(socket, :dict_data, dict_code, reason)}

        {:ok, dict_data} ->
          form =
            Map.merge(Support.empty_dict_data_form(), dict_data)
            |> Map.put("isDefault", if(dict_data["isDefault"] == 1, do: "true", else: "false"))

          {:noreply,
           assign(socket, dict_data_form: form, dict_feedback: nil, active_modal: "dict-data")}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("save-dict-data", params, socket) do
    if Support.permission_socket?(socket, "dictionary:create") or
         Support.permission_socket?(socket, "dictionary:update") do
      dict_code = String.trim(params["dictCode"] || "")

      result =
        if dict_code == "",
          do: Dictionary.create_dict_data(params, authorization: self_authorization(socket)),
          else:
            Dictionary.update_dict_data(dict_code, params,
              authorization: self_authorization(socket)
            )

      operation = if dict_code == "", do: {"dictionary", "create"}, else: {"dictionary", "update"}

      case OperationAudit.record(result, socket, operation, dict_code) do
        {:ok, _dict_data} ->
          dict_type = params["dictType"] || socket.assigns.selected_dict_type

          case AdminReadSupport.dictionary_data_page(
                 socket,
                 dict_type,
                 dict_page_params(socket, 1)
               ) do
            {:ok, page} ->
              {:noreply,
               assign(socket,
                 selected_dict_type: dict_type,
                 dict_data_rows: page.items,
                 dict_data_total: page.total,
                 page_nums: Map.put(socket.assigns.page_nums, "dict-data", 1),
                 dict_data_form: Support.empty_dict_data_form(dict_type),
                 active_modal: nil,
                 dict_feedback: if(dict_code == "", do: "字典数据已创建", else: "字典数据已更新")
               )}

            {:error, reason} ->
              {:noreply,
               dictionary_read_failure(socket, reason, "字典数据已保存，但列表刷新失败，请重试", active_modal: nil)}
          end

        error ->
          {:noreply, assign(socket, dict_feedback: Support.form_error(error))}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("delete-dict-data", %{"dict-code" => dict_code}, socket) do
    if Support.permission_socket?(socket, "dictionary:delete") do
      result = Dictionary.delete_dict_data(dict_code, authorization: self_authorization(socket))

      case OperationAudit.record(result, socket, {"dictionary", "delete"}, dict_code) do
        :ok ->
          case AdminReadSupport.dictionary_data_page(
                 socket,
                 socket.assigns.selected_dict_type,
                 dict_page_params(socket, 1)
               ) do
            {:ok, page} ->
              {:noreply,
               assign(socket,
                 dict_data_rows: page.items,
                 dict_data_total: page.total,
                 page_nums: Map.put(socket.assigns.page_nums, "dict-data", 1),
                 dict_data_form: Support.empty_dict_data_form(socket.assigns.selected_dict_type),
                 active_modal: nil,
                 dict_feedback: "字典数据已删除"
               )}

            {:error, reason} ->
              {:noreply,
               dictionary_read_failure(socket, reason, "字典数据已删除，但列表刷新失败，请重试", active_modal: nil)}
          end

        error ->
          {:noreply, assign(socket, dict_feedback: Support.form_error(error))}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("refresh-logs", _params, socket) do
    if Support.authenticated_socket?(socket) do
      results = Support.load_logs_for_socket_result(socket, current_log_filters(socket))
      login = apply_log_page(socket, "login-logs", 1, results.login)
      login_feedback = combined_log_feedback(login, results.login, "login-log:read")
      operation = apply_log_page(login, "operation-logs", 1, results.operation)

      operation_feedback =
        combined_log_feedback(operation, results.operation, "operation-log:read")

      feedback =
        case {results.login, results.operation} do
          {{:error, :permission_denied}, {:error, :permission_denied}} ->
            operation.assigns.log_feedback

          _ ->
            login_feedback || operation_feedback
        end

      {:noreply, assign(operation, log_feedback: feedback)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("refresh-login-logs", _params, socket) do
    if Support.authenticated_socket?(socket) do
      filter = Map.get(socket.assigns, :login_log_filter, %{"username" => "", "status" => ""})
      requested_page = get_in(socket.assigns, [:page_nums, "login-logs"]) || 1
      query = filter |> AuditEvents.login_query() |> Map.put("pageNum", requested_page)
      result = AdminReadSupport.login_logs_page(socket, query)
      {:noreply, apply_log_page(socket, "login-logs", requested_page, result)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("refresh-operation-logs", _params, socket) do
    if Support.authenticated_socket?(socket) do
      filter = Map.get(socket.assigns, :operation_log_filter, %{})
      requested_page = get_in(socket.assigns, [:page_nums, "operation-logs"]) || 1

      result =
        AdminReadSupport.operation_logs_page(socket, Map.put(filter, "pageNum", requested_page))

      {:noreply, apply_log_page(socket, "operation-logs", requested_page, result)}
    else
      {:noreply, socket}
    end
  end

  defp apply_log_page(socket, panel, page, {:ok, result}) do
    {rows_key, total_key, _message} = log_page_keys(panel)

    assign(socket, [
      {rows_key, result.rows},
      {total_key, result.total},
      page_nums: Map.put(socket.assigns.page_nums, panel, page),
      log_feedback: nil
    ])
  end

  defp apply_log_page(socket, panel, _page, {:error, reason}) do
    {rows_key, _total_key, message} = log_page_keys(panel)
    ReadFailure.handle(socket, rows_key, :log_feedback, reason, message)
  end

  # 合并刷新允许只读取其中一类日志；缺少另一类权限时不覆盖合法页面的成功反馈。
  defp combined_log_feedback(socket, {:error, :permission_denied}, permission) do
    if Support.permission_socket?(socket, permission), do: socket.assigns.log_feedback, else: nil
  end

  defp combined_log_feedback(socket, _result, _permission), do: socket.assigns.log_feedback

  defp log_page_keys("login-logs"),
    do: {:login_log_rows, :login_log_total, "登录日志刷新失败，请重试"}

  defp log_page_keys("operation-logs"),
    do: {:operation_log_rows, :operation_log_total, "操作审计刷新失败，请重试"}

  # 字典类型和条目共享同一读权限及全局范围；授权失败必须一起清理。
  defp dictionary_read_failure(socket, reason, message, extra \\ []) do
    ReadFailure.handle(socket, :dict_type_rows, :dict_feedback, reason, message, extra)
  end

  defp current_log_filters(socket) do
    %{
      "login" =>
        socket.assigns
        |> Map.get(:login_log_filter, %{"username" => "", "status" => ""})
        |> AuditEvents.login_query()
        |> reset_log_page(),
      "operation" => reset_log_page(Map.get(socket.assigns, :operation_log_filter, %{}))
    }
  end

  defp reset_log_page(filter), do: Map.put(filter, "pageNum", 1)

  defp dict_page_params(socket, page, filter \\ nil) do
    filter = filter || socket.assigns[:dict_data_filter] || %{}

    %{
      "pageNum" => page,
      "pageSize" => get_in(socket.assigns, [:page_sizes, "dict-data"]) || 50,
      "keyword" => filter["keyword"] || ""
    }
  end

  defp self_authorization(socket) do
    principal =
      (socket.assigns[:current_user] || %{})
      |> Map.put(:permissions, List.wrap(socket.assigns[:permissions]))

    %{principal: principal}
  end
end
