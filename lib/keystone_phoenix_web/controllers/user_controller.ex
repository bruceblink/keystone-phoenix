defmodule KeystonePhoenixWeb.UserController do
  use KeystonePhoenixWeb, :controller

  alias KeystonePhoenixWeb.UserImportFailure

  plug KeystonePhoenixWeb.Plugs.RejectApiKey
       when action in [:create, :import, :delete, :delete_single, :reset_password]

  # 普通用户写操作遵循账号 MFA 策略；用户导入始终要求 AAL2。
  plug KeystonePhoenixWeb.Plugs.RequireMfaStepUp
       when action in [
              :create,
              :update,
              :delete,
              :delete_single,
              :reset_password,
              :change_status
            ]

  plug KeystonePhoenixWeb.Plugs.RequireMfaStepUp, [enforce: true] when action in [:import]

  plug KeystonePhoenixWeb.Plugs.Authenticate,
       [
         permissions: %{
           list: "user:read",
           show: "user:read",
           create: "user:create",
           update: "user:update",
           delete: "user:delete",
           delete_single: "user:delete",
           reset_password: "user:reset-password",
           change_status: "user:update",
           export: "user:export",
           import: "user:import"
         },
         data_scope: %{
           show: {:user, "user_id"},
           create: {:dept, "deptId"},
           update: {:user_update, "user_id"},
           delete: {:users, "ids"},
           delete_single: {:user, "user_id"},
           reset_password: {:user, "user_id"},
           change_status: {:user, "user_id"}
         }
       ]
       when action in [
              :list,
              :show,
              :create,
              :update,
              :delete,
              :delete_single,
              :reset_password,
              :change_status,
              :export,
              :import
            ]

  alias KeystonePhoenix.Excel
  alias KeystonePhoenix.User
  alias KeystonePhoenix.User.PasswordPolicy
  alias KeystonePhoenixWeb.ApiResponse
  alias KeystonePhoenixWeb.ExcelResponse
  alias KeystonePhoenixWeb.NativeContract

  @user_export_headers [
    "用户ID",
    "职位ID",
    "职位名称",
    "角色ID",
    "角色名称",
    "部门ID",
    "部门名称",
    "用户名",
    "用户昵称",
    "用户类型",
    "邮件",
    "号码",
    "性别",
    "用户头像",
    "状态",
    "IP",
    "登录时间",
    "创建者ID",
    "创建者",
    "创建时间",
    "修改者ID",
    "修改者",
    "修改时间",
    "备注"
  ]

  @doc "Returns a paginated list of users."
  def list(conn, params) do
    case User.list_users(NativeContract.user_filter_params(params), conn.assigns.current_user) do
      %{} = page -> json(conn, ApiResponse.ok(NativeContract.users_page(page, params)))
      {:error, reason} -> render_error(conn, reason)
    end
  end

  @doc "Returns a user without exposing its password."
  def show(conn, %{"user_id" => user_id}) do
    actor = conn.assigns.current_user

    case User.get_user(user_id, actor) do
      {:ok, user} ->
        json(
          conn,
          ApiResponse.ok(NativeContract.user(User.user_to_map_with_relations(user, actor)))
        )

      {:error, :not_found} ->
        render_error(conn, :not_found)
    end
  end

  @doc "Creates a local user."
  def create(conn, params) do
    options = [
      authorization: %{principal: conn.assigns.current_user, permission: "user:create"}
    ]

    with {:ok, attrs} <- native_user_params(params),
         :ok <- User.Authorization.authorize_create(attrs, options),
         :ok <- validate_create_identity(params),
         {:ok, user} <- User.create_user(attrs, options) do
      conn |> put_status(:created) |> json(ApiResponse.ok(native_user(user)))
    else
      {:error, reason} -> render_error(conn, reason)
    end
  end

  @doc "Updates editable fields for a local user."
  def update(conn, %{"user_id" => user_id} = params) do
    with {:ok, attrs} <- native_user_params(params, :update),
         {:ok, user} <-
           User.update_user(user_id, attrs,
             authorization: %{
               principal: conn.assigns.current_user,
               permission: "user:update"
             }
           ) do
      json(conn, ApiResponse.ok(native_user(user)))
    else
      {:error, reason} -> render_error(conn, reason)
    end
  end

  @doc "Soft deletes one or more local users."
  def delete(conn, %{"ids" => ids}), do: delete_users(conn, ids, false)

  def delete(conn, %{"user_id" => user_id}), do: delete_users(conn, user_id, true)

  def delete(conn, _params), do: render_error(conn, :invalid_ids)

  def delete_single(conn, %{"user_id" => user_id}), do: delete_users(conn, user_id, true)

  defp delete_users(conn, user_ids, single?) do
    # 与 Native 一致，批量编号允许逗号两侧的空格。
    ids = user_ids |> String.split(",") |> Enum.map(&String.trim/1)

    case User.delete_users(ids,
           authorization: %{
             principal: conn.assigns.current_user,
             permission: "user:delete"
           }
         ) do
      :ok ->
        count =
          user_ids |> String.split(",") |> Enum.map(&String.trim/1) |> Enum.uniq() |> length()

        json(conn, ApiResponse.ok(%{"deleted" => if(single?, do: true, else: count)}))

      {:error, :invalid_ids} ->
        render_error(conn, :invalid_ids)

      {:error, :not_found} ->
        render_error(conn, :not_found)

      {:error, :protected_user} ->
        render_error(conn, :protected_user)

      {:error, :update_failed} ->
        render_error(conn, :update_failed)

      {:error, :unavailable} ->
        render_error(conn, :unavailable)

      {:error, reason}
      when reason in [:permission_denied, :data_scope_denied, :authorization_unavailable] ->
        render_error(conn, reason)
    end
  end

  @doc "Replaces a user's password."
  def reset_password(conn, %{"user_id" => user_id} = params) do
    case User.reset_password(user_id, NativeContract.user_params(params),
           authorization: %{
             principal: conn.assigns.current_user,
             permission: "user:reset-password"
           }
         ) do
      {:ok, user} -> json(conn, ApiResponse.ok(native_user(user)))
      {:error, :not_found} -> render_error(conn, :not_found)
      {:error, :unavailable} -> render_error(conn, :unavailable)
      {:error, changeset} -> render_error(conn, changeset)
    end
  end

  @doc "Enables or disables a local user."
  def change_status(conn, %{"user_id" => user_id, "enabled" => enabled})
      when is_boolean(enabled) do
    change_status(conn, %{"user_id" => user_id, "status" => if(enabled, do: 1, else: 0)})
  end

  def change_status(conn, %{"user_id" => user_id, "status" => status}) do
    case User.change_status(user_id, status,
           authorization: %{
             principal: conn.assigns.current_user,
             permission: "user:update"
           }
         ) do
      {:ok, user} -> json(conn, ApiResponse.ok(native_user(user)))
      {:error, :not_found} -> render_error(conn, :not_found)
      {:error, changeset} -> render_error(conn, changeset)
    end
  end

  def change_status(conn, %{"user_id" => _user_id}) do
    render_error(conn, :invalid_status)
  end

  defp native_user(user) do
    legacy = User.user_to_map_with_relations(user)
    NativeContract.user(legacy)
  end

  defp native_user_params(params), do: native_user_params(params, :create)

  defp native_user_params(params, :update) do
    with :ok <- NativeContract.validate_user_update_params(params) do
      {:ok, NativeContract.user_update_params(params)}
    end
  end

  defp native_user_params(params, :create) do
    with :ok <- NativeContract.validate_user_params(params) do
      {:ok, NativeContract.user_params(params)}
    end
  end

  # Native 创建用户时先拒绝空白用户名和展示名，再运行密码策略。
  defp validate_create_identity(params) do
    username = Map.get(params, "username", Map.get(params, :username))

    display_name =
      case Map.fetch(params, "displayName") do
        {:ok, value} ->
          value

        :error ->
          Map.get(params, "nickname", Map.get(params, "nickName", Map.get(params, :nickname)))
      end

    if PasswordPolicy.blank?(username) or PasswordPolicy.blank?(display_name),
      do: {:error, :invalid_user_identity},
      else: :ok
  end

  @doc "Exports all users matching the current filters."
  def export(conn, params) do
    case export_workbook(params, conn.assigns.current_user) do
      {:ok, binary} ->
        ExcelResponse.send_xlsx(conn, "users.xlsx", binary)

      {:error, reason} when reason in [:permission_denied, :data_scope_denied] ->
        conn |> put_status(:forbidden) |> json(ApiResponse.error(reason, "没有导出权限"))

      {:error, reason} when reason in [:authorization_unavailable, :service_unavailable] ->
        conn |> put_status(:service_unavailable) |> json(ApiResponse.error(reason, "导出暂不可用"))

      {:error, _reason} ->
        ExcelResponse.render_error(conn, "Excel 导出失败")
    end
  end

  @doc "Builds the authorized user workbook for HTTP and LiveView downloads."
  def export_workbook(params, actor) when is_map(params) and is_map(actor) do
    with {:ok, rows} <-
           Excel.all_rows_result(
             &User.list_users_for_export(&1, actor),
             NativeContract.user_filter_params(params)
           ) do
      Excel.export(@user_export_headers, Enum.map(rows, &user_export_row/1), "users.xlsx")
    end
  rescue
    _error -> {:error, :service_unavailable}
  end

  def export_workbook(_params, _actor), do: {:error, :authorization_required}

  @doc "Imports users from the first worksheet in an XLSX upload."
  def import(conn, %{"file" => %Plug.Upload{} = upload}) do
    case import_file(upload.path, upload.filename, conn.assigns.current_user) do
      {:ok, result} -> json(conn, ApiResponse.ok(result))
      {:error, reason} -> ExcelResponse.render_error(conn, import_error_message(reason))
    end
  end

  def import(conn, _params), do: ExcelResponse.render_error(conn, "导入文件不能为空")

  @doc "Imports one uploaded XLSX file with the existing row and scope checks."
  def import_file(path, filename, actor)
      when is_binary(path) and is_binary(filename) and is_map(actor) do
    with {:ok, rows} <- Excel.import_rows(path, filename),
         {:ok, records} <- Excel.rows_to_maps(rows) do
      {:ok, import_records(records, actor)}
    end
  end

  defp user_export_row(row) do
    Enum.map(
      [
        "userId",
        "postId",
        "postName",
        "roleId",
        "roleName",
        "deptId",
        "deptName",
        "username",
        "nickname",
        "userType",
        "email",
        "phoneNumber",
        "sex",
        "avatar",
        "status",
        "loginIp",
        "loginDate",
        "creatorId",
        "creatorName",
        "createTime",
        "updaterId",
        "updaterName",
        "updateTime",
        "remark"
      ],
      &Map.get(row, &1)
    )
  end

  defp import_records(records, actor) do
    {success, failed} =
      records
      |> Enum.with_index(2)
      |> Enum.reduce({0, []}, fn {record, row_number}, {success, failed} ->
        record = normalize_import_params(record)

        case User.create_user(record,
               authorization: %{principal: actor, permission: "user:import"}
             ) do
          {:ok, _user} ->
            {success + 1, failed}

          {:error, reason} ->
            {success, [UserImportFailure.to_map(row_number, record, reason) | failed]}
        end
      end)

    %{"total" => length(records), "success" => success, "failed" => Enum.reverse(failed)}
  end

  defp normalize_import_params(record) do
    Enum.reduce(["deptId", "sex", "status", "roleId", "postId"], record, fn key, result ->
      Map.update(result, key, nil, &integer_value/1)
    end)
  end

  defp integer_value(nil), do: nil
  defp integer_value(value) when is_integer(value), do: value
  defp integer_value(value) when is_float(value), do: trunc(value)

  defp integer_value(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {number, ""} -> number
      _ -> value
    end
  end

  defp integer_value(value), do: value

  defp import_error_message(:invalid_headers), do: "Excel 表头无效"
  defp import_error_message(:empty_sheet), do: "Excel 工作表为空"
  defp import_error_message(:invalid_workbook), do: "Excel 文件无效或超过大小限制"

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
    |> json(ApiResponse.error(:resource_not_found, "找不到请求的用户"))
  end

  defp render_error(conn, :invalid_ids) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(ApiResponse.error(:validation_failed, "用户编号无效"))
  end

  defp render_error(conn, :protected_user) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(ApiResponse.error(:validation_failed, "当前用户或管理员不能删除"))
  end

  defp render_error(conn, :update_failed) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(ApiResponse.error(:validation_failed, "用户更新失败"))
  end

  defp render_error(conn, :unavailable) do
    conn
    |> put_status(:service_unavailable)
    |> json(ApiResponse.error(:authorization_unavailable, "认证会话暂不可用"))
  end

  defp render_error(conn, :invalid_status) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(ApiResponse.error(:validation_failed, "用户状态无效"))
  end

  defp render_error(conn, :invalid_user_identity) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(ApiResponse.error(:validation_failed, "用户名和展示名不能为空"))
  end

  defp render_error(conn, :protected_admin_membership) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(ApiResponse.error(:role_protected, "系统管理员角色关联不能撤销"))
  end

  defp render_error(conn, :role_assignment_forbidden) do
    conn
    |> put_status(:forbidden)
    |> json(ApiResponse.error(:permission_denied, "没有角色分配权限"))
  end

  defp render_error(conn, :role_codes_unsupported) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(ApiResponse.error(:validation_failed, "角色编码无效、不存在或已停用"))
  end

  defp render_error(conn, :invalid_dept_id) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(ApiResponse.error(:validation_failed, "部门编号无效"))
  end

  defp render_error(conn, reason)
       when reason in [:dept_not_found, :post_not_found, :role_not_found] do
    message =
      %{
        dept_not_found: "部门不存在",
        post_not_found: "岗位不存在",
        role_not_found: "角色不存在"
      }[reason]

    conn
    |> put_status(:unprocessable_entity)
    |> json(ApiResponse.error(:validation_failed, message))
  end

  defp render_error(conn, changeset) do
    case PasswordPolicy.error_code(changeset) do
      nil ->
        errors =
          Ecto.Changeset.traverse_errors(changeset, fn {message, _opts} -> message end)

        conn
        |> put_status(:unprocessable_entity)
        |> json(ApiResponse.error(:validation_failed, "参数校验失败", errors))

      code ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(ApiResponse.error(code, "密码不符合安全策略"))
    end
  end
end
