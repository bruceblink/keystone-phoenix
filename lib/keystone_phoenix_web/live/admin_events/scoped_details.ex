defmodule KeystonePhoenixWeb.Live.AdminEvents.ScopedDetails do
  @moduledoc "用户和部门编辑详情必须重新读取当前授权范围，不能信任页面缓存。"

  import Phoenix.Component, only: [assign: 2]

  alias KeystonePhoenix.Authz
  alias KeystonePhoenix.Authz.Principal
  alias KeystonePhoenix.Department
  alias KeystonePhoenix.Identity
  alias KeystonePhoenix.User
  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure
  alias KeystonePhoenixWeb.Live.AdminSupport, as: Support

  def edit_user(socket, user_id) do
    case require_permission(socket, "user:update") do
      :ok ->
        case read_user(socket, user_id) do
          {:ok, user} ->
            form =
              Support.empty_user_form()
              |> Map.merge(user)
              |> Map.put("enabled", user["status"] in [1, "1", true])
              |> Map.put(
                "roleCodes",
                Enum.join(user["roles"] || user["roleCodes"] || List.wrap(user["roleKey"]), ",")
              )
              |> Map.put("roleCodesDirty", false)

            {:noreply, assign(socket, user_form: form, user_feedback: nil, active_modal: "user")}

          {:error, reason} ->
            {:noreply, user_error(socket, user_id, reason)}
        end

      {:error, :authorization_unavailable} ->
        {:noreply, user_error(socket, user_id, :authorization_unavailable)}

      {:error, _reason} ->
        {:noreply, socket}
    end
  end

  def edit_department(socket, dept_id) do
    case require_permission(socket, "department:update") do
      :ok ->
        case read_department(socket, dept_id) do
          {:ok, dept} ->
            {:noreply,
             assign(socket,
               dept_form: Map.merge(Support.empty_dept_form(), dept),
               dept_feedback: nil,
               active_modal: "dept"
             )}

          {:error, reason} ->
            {:noreply, department_error(socket, dept_id, reason)}
        end

      {:error, :authorization_unavailable} ->
        {:noreply, department_error(socket, dept_id, :authorization_unavailable)}

      {:error, _reason} ->
        {:noreply, socket}
    end
  end

  defp read_user(socket, user_id) do
    with :ok <- require_cached(socket, :user_rows, "userId", user_id),
         :ok <- require_permission(socket, "user:read"),
         {:ok, user} <- User.get_user(user_id, socket.assigns.current_user) do
      User.Presentation.scoped_detail(user, socket.assigns.current_user)
    end
  rescue
    _error -> {:error, :service_unavailable}
  end

  defp read_department(socket, dept_id) do
    with :ok <- require_cached(socket, :dept_rows, "deptId", dept_id),
         :ok <- require_permission(socket, "department:read"),
         {:ok, dept} <- Department.get_dept(dept_id, socket.assigns.current_user) do
      {:ok, Department.dept_to_map(dept)}
    end
  rescue
    _error -> {:error, :service_unavailable}
  end

  # 保留当前页面操作契约，但缓存只用于选择目标，不提供授权或详情内容。
  defp require_cached(socket, key, id_key, id) do
    if Enum.any?(socket.assigns[key] || [], &(to_string(&1[id_key]) == id)),
      do: :ok,
      else: {:error, :not_found}
  end

  defp require_permission(socket, permission) do
    case socket.assigns[:current_user] do
      user when is_map(user) ->
        actor =
          Principal.from_user(
            Map.put(user, :permissions, List.wrap(socket.assigns[:permissions]))
          )

        cond do
          not Principal.roles_available?(actor) ->
            {:error, :authorization_unavailable}

          not Identity.canonical?(Principal.scope_subject_id(actor)) ->
            {:error, :permission_denied}

          true ->
            Authz.authorize(actor, permission)
        end

      _ ->
        {:error, :permission_denied}
    end
  end

  defp user_error(socket, user_id, reason) do
    if ReadFailure.authorization_failure?(reason) do
      ReadFailure.handle(socket, :user_rows, :user_feedback, reason, "没有读取权限")
    else
      user_target_error(socket, user_id, reason)
    end
  end

  defp user_target_error(socket, user_id, reason) do
    old_rows = socket.assigns[:user_rows] || []
    rows = remaining_rows(old_rows, "userId", user_id, reason)
    total = socket.assigns[:user_total] || length(old_rows)
    removed = length(old_rows) - length(rows)

    assign(socket,
      user_rows: rows,
      user_total: if(reason == :permission_denied, do: 0, else: max(total - removed, 0)),
      selected_user_ids:
        Enum.filter(socket.assigns[:selected_user_ids] || [], fn id ->
          Enum.any?(rows, &(to_string(&1["userId"]) == to_string(id)))
        end),
      user_form: Support.empty_user_form(),
      active_modal: nil,
      user_feedback: detail_feedback(reason, "用户")
    )
  end

  defp department_error(socket, dept_id, reason) do
    if ReadFailure.authorization_failure?(reason) do
      ReadFailure.handle(socket, :dept_rows, :dept_feedback, reason, "没有读取权限")
    else
      department_target_error(socket, dept_id, reason)
    end
  end

  defp department_target_error(socket, dept_id, reason) do
    rows = remaining_rows(socket.assigns[:dept_rows] || [], "deptId", dept_id, reason)

    assign(socket,
      dept_rows: rows,
      dept_form: Support.empty_dept_form(),
      active_modal: nil,
      dept_feedback: detail_feedback(reason, "部门")
    )
  end

  defp remaining_rows(_rows, _key, _id, :permission_denied), do: []

  defp remaining_rows(rows, key, id, :not_found),
    do: Enum.reject(rows, &(to_string(&1[key]) == id))

  defp remaining_rows(rows, _key, _id, _reason), do: rows

  defp detail_feedback(:not_found, label),
    do: Support.read_error_feedback(:not_found, "找不到指定#{label}")

  defp detail_feedback(:permission_denied, _label),
    do: Support.read_error_feedback(:permission_denied, "没有读取权限")

  defp detail_feedback(reason, label),
    do: Support.read_error_feedback(reason, "#{label}详情读取失败，请重试")
end
