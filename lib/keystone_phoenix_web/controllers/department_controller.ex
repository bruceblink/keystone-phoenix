defmodule KeystonePhoenixWeb.DepartmentController do
  use KeystonePhoenixWeb, :controller

  plug KeystonePhoenixWeb.Plugs.Authenticate,
    permissions: %{
      list: "department:read",
      dropdown: "department:read",
      create: "department:create",
      update: "department:update",
      delete: "department:delete"
    },
    data_scope: %{
      update: {:dept, "dept_id"},
      delete: {:dept, "dept_id"}
    }

  alias KeystonePhoenix.Department
  alias KeystonePhoenixWeb.ApiResponse
  alias KeystonePhoenixWeb.ManagementContract

  @doc "Returns departments in display order."
  def list(conn, params) do
    render_list(conn, Department.list_depts(params, conn.assigns.current_user))
  end

  @doc "Returns the department dropdown source."
  def dropdown(conn, _params) do
    render_list(conn, Department.list_depts(%{}, conn.assigns.current_user))
  end

  defp render_list(conn, {:error, reason}), do: render_error(conn, reason)

  defp render_list(conn, rows),
    do: json(conn, ApiResponse.ok(Enum.map(rows, &ManagementContract.department/1)))

  @doc "Creates a department."
  def create(conn, params) do
    params = ManagementContract.department_params(params)

    case Department.create_dept(params, authorization: %{principal: conn.assigns.current_user}) do
      {:ok, dept} ->
        conn
        |> put_status(:created)
        |> json(ApiResponse.ok(Department.dept_to_map(dept) |> ManagementContract.department()))

      {:error, reason} ->
        render_error(conn, reason)
    end
  end

  @doc "Updates a department."
  def update(conn, %{"dept_id" => dept_id} = params) do
    params =
      params
      |> ManagementContract.department_params()
      |> Map.drop(["code", "deptCode"])

    case Department.update_dept(dept_id, params,
           authorization: %{principal: conn.assigns.current_user}
         ) do
      {:ok, dept} ->
        json(
          conn,
          ApiResponse.ok(Department.dept_to_map(dept) |> ManagementContract.department())
        )

      {:error, reason} ->
        render_error(conn, reason)
    end
  end

  @doc "Soft deletes a department."
  def delete(conn, %{"dept_id" => dept_id}) do
    case Department.delete_dept(dept_id, authorization: %{principal: conn.assigns.current_user}) do
      :ok -> json(conn, ApiResponse.ok(%{"deleted" => true}))
      {:error, reason} -> render_error(conn, reason)
    end
  end

  defp render_error(conn, :permission_denied) do
    conn |> put_status(:forbidden) |> json(ApiResponse.error(:permission_denied, "没有操作权限"))
  end

  defp render_error(conn, :data_scope_denied) do
    conn |> put_status(:forbidden) |> json(ApiResponse.error(:data_scope_denied, "没有数据权限"))
  end

  defp render_error(conn, :service_unavailable) do
    conn
    |> put_status(:service_unavailable)
    |> json(ApiResponse.error(:service_unavailable, "数据读取暂不可用"))
  end

  defp render_error(conn, :authorization_unavailable) do
    conn
    |> put_status(:service_unavailable)
    |> json(ApiResponse.error(:authorization_unavailable, "授权服务暂不可用"))
  end

  defp render_error(conn, :not_found) do
    conn
    |> put_status(:not_found)
    |> json(ApiResponse.error(:resource_not_found, "找不到请求的部门"))
  end

  defp render_error(conn, reason)
       when reason in [
              :parent_not_found,
              :parent_disabled,
              :invalid_parent,
              :name_exists,
              :status_invalid,
              :has_children,
              :has_users,
              :update_failed
            ] do
    messages = %{
      parent_not_found: "父部门不存在",
      parent_disabled: "父部门已停用",
      invalid_parent: "父部门无效",
      name_exists: "同级部门名称已存在",
      status_invalid: "部门存在启用的子部门，不能停用",
      has_children: "部门存在子部门，不能删除",
      has_users: "部门存在用户，不能删除",
      update_failed: "部门更新失败"
    }

    conn
    |> put_status(:unprocessable_entity)
    |> json(ApiResponse.error(:validation_failed, Map.fetch!(messages, reason)))
  end

  defp render_error(conn, %Ecto.Changeset{} = changeset) do
    errors = Ecto.Changeset.traverse_errors(changeset, fn {message, _opts} -> message end)

    conn
    |> put_status(:unprocessable_entity)
    |> json(ApiResponse.error(:validation_failed, "参数校验失败", errors))
  end
end
