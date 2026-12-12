defmodule KeystonePhoenixWeb.Live.AdminEvents.ResourceDetails do
  @moduledoc "Reads current authorized resource details before opening a cached list selection."

  import Phoenix.Component, only: [assign: 2]

  alias KeystonePhoenix.{Config, Dictionary, Menu, Notice, Post, Role}
  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure
  alias KeystonePhoenixWeb.Live.AdminSupport, as: Support

  # Static dispatch only: event parameters never choose a module or function.
  @resources %{
    notice:
      {:notice_rows, "noticeId", :notice_form, :notice_feedback, :notice_total,
       :selected_notice_ids, "公告", Notice, :get_notice, :notice_to_map, :empty_notice_form},
    config:
      {:config_rows, "configId", :config_form, :config_feedback, :config_total, nil, "配置", Config,
       :get_config, :config_to_map, :empty_config_form},
    post:
      {:post_rows, "postId", :post_form, :post_feedback, :post_total, :selected_post_ids, "岗位",
       Post, :get_post, :post_to_map, :empty_post_form},
    dict_type:
      {:dict_type_rows, "dictId", :dict_type_form, :dict_feedback, nil, nil, "字典类型", Dictionary,
       :get_dict_type, :dict_type_to_map, :empty_dict_type_form},
    dict_data:
      {:dict_data_rows, "dictCode", :dict_data_form, :dict_feedback, :dict_data_total, nil,
       "字典数据", Dictionary, :get_dict_data, :dict_data_to_map, :empty_dict_data_form},
    role:
      {:role_rows, "roleId", :role_form, :role_feedback, :role_total, :selected_role_ids, "角色",
       Role, :get_role, :role_to_map, :empty_role_form},
    menu:
      {:menu_rows, "menuId", :menu_form, :menu_feedback, nil, nil, "菜单", Menu, :get_menu,
       :menu_to_map, :empty_menu_form}
  }

  @doc "A cached row identifies the target only; content comes from the authorized domain query."
  def read(socket, kind, id) do
    {rows_key, id_key, _, _, _, _, _, module, getter, mapper, _} = Map.fetch!(@resources, kind)
    rows = socket.assigns[rows_key] || []

    with true <- Enum.any?(rows, &(row_id(&1, id_key) == id)),
         {:ok, record} <- apply(module, getter, [id, Support.authorization_options(socket)]),
         row <- apply(module, mapper, [record]),
         true <- row_id(row, id_key) == id do
      {:ok, row}
    else
      false -> {:error, :not_found}
      {:error, reason} -> {:error, reason}
    end
  rescue
    _error -> {:error, :service_unavailable}
  end

  @doc "Closes the editor on failure and removes data no longer authorized."
  def reject(socket, kind, id, reason) do
    if ReadFailure.authorization_failure?(reason) do
      {rows_key, _, _, feedback_key, _, _, label, _, _, _, _} = Map.fetch!(@resources, kind)
      message = authorization_message(kind, reason, label)
      ReadFailure.handle(socket, rows_key, feedback_key, reason, message)
    else
      reject_detail(socket, kind, id, reason)
    end
  end

  defp authorization_message(kind, _reason, _label) when kind in [:dict_type, :dict_data],
    do: "字典详情授权失败，请重试"

  defp authorization_message(_kind, reason, _label)
       when reason in [:permission_denied, :authorization_required, :forbidden],
       do: "没有读取权限"

  defp authorization_message(_kind, :data_scope_denied, _label), do: "没有数据权限"

  defp authorization_message(_kind, _reason, label), do: "#{label}详情读取失败，请重试"

  defp reject_detail(socket, kind, id, reason) do
    {rows_key, id_key, form_key, feedback_key, total_key, selection_key, label, _, _, _, empty} =
      Map.fetch!(@resources, kind)

    old_rows = socket.assigns[rows_key] || []
    rows = remaining_rows(old_rows, id_key, id, reason)

    attrs = %{
      rows_key => rows,
      form_key => apply(Support, empty, []),
      feedback_key => detail_feedback(reason, label),
      :active_modal => nil
    }

    attrs =
      attrs
      |> adjust_total(socket, total_key, old_rows, rows, reason)
      |> adjust_selection(socket, selection_key, rows, id_key)
      |> clear_related(socket, kind, id, reason)

    assign(socket, attrs)
  end

  defp remaining_rows(_rows, _key, _id, reason)
       when reason in [:permission_denied, :data_scope_denied],
       do: []

  defp remaining_rows(rows, key, id, :not_found),
    do: Enum.reject(rows, &(row_id(&1, key) == id))

  defp remaining_rows(rows, _key, _id, _reason), do: rows

  defp adjust_total(attrs, _socket, nil, _old, _rows, _reason), do: attrs

  defp adjust_total(attrs, socket, key, old, rows, reason) do
    total =
      if reason in [:permission_denied, :data_scope_denied],
        do: 0,
        else: max((socket.assigns[key] || length(old)) - (length(old) - length(rows)), 0)

    Map.put(attrs, key, total)
  end

  defp adjust_selection(attrs, _socket, nil, _rows, _id_key), do: attrs

  defp adjust_selection(attrs, socket, key, rows, id_key) do
    visible = MapSet.new(rows, &row_id(&1, id_key))
    selected = Enum.filter(socket.assigns[key] || [], &MapSet.member?(visible, to_string(&1)))
    Map.put(attrs, key, selected)
  end

  defp clear_related(attrs, socket, :role, id, reason) do
    page_rows = remaining_rows(socket.assigns[:role_page_rows] || [], "roleId", id, reason)

    attrs = Map.put(attrs, :role_page_rows, page_rows)

    if reason in [:permission_denied, :data_scope_denied] or
         (reason == :not_found and socket.assigns[:selected_role_id] == id) do
      Map.merge(attrs, %{
        selected_role_id: "",
        selected_role_name: "",
        allocated_role_user_rows: [],
        unallocated_role_user_rows: [],
        role_user_totals: %{allocated: 0, unallocated: 0}
      })
    else
      attrs
    end
  end

  defp clear_related(attrs, socket, :dict_type, id, reason) do
    selected = socket.assigns[:selected_dict_type]

    selected_removed? =
      Enum.any?(socket.assigns[:dict_type_rows] || [], fn row ->
        row_id(row, "dictId") == id and row["dictType"] == selected
      end)

    if reason in [:permission_denied, :data_scope_denied] or
         (reason == :not_found and selected_removed?) do
      Map.merge(attrs, %{dict_data_rows: [], dict_data_total: 0, selected_dict_type: ""})
    else
      attrs
    end
  end

  defp clear_related(attrs, _socket, :menu, _id, _reason),
    do: Map.put(attrs, :menu_role_codes, [])

  defp clear_related(attrs, _socket, _kind, _id, _reason), do: attrs

  defp row_id(row, "menuId"), do: to_string(row["menuId"] || row["id"])
  defp row_id(row, key), do: to_string(row[key])

  defp detail_feedback(:not_found, label),
    do: Support.read_error_feedback(:not_found, "找不到指定#{label}")

  defp detail_feedback(:permission_denied, _label),
    do: Support.read_error_feedback(:permission_denied, "没有读取权限")

  defp detail_feedback(:data_scope_denied, _label),
    do: Support.read_error_feedback(:data_scope_denied, "没有数据权限")

  defp detail_feedback(reason, label),
    do: Support.read_error_feedback(reason, "#{label}详情读取失败，请重试")
end
