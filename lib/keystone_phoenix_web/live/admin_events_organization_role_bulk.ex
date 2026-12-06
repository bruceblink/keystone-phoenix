defmodule KeystonePhoenixWeb.Live.AdminEvents.OrganizationRoleBulk do
  @moduledoc "角色页面的批量删除事件。"

  import Phoenix.Component, only: [assign: 2]

  alias KeystonePhoenix.Role
  alias KeystonePhoenixWeb.Live.OperationAudit
  alias KeystonePhoenixWeb.Live.AdminEvents.OrganizationRoleReload
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback
  alias KeystonePhoenixWeb.Live.AdminSupport, as: Support

  # 只为有权限且已选中角色的用户打开确认框，不执行删除。
  def open_confirmation(socket) do
    if Support.permission_socket?(socket, "role:delete") and
         socket.assigns.selected_role_ids != [] do
      {:noreply, assign(socket, active_modal: "role-delete", role_feedback: nil)}
    else
      {:noreply, socket}
    end
  end

  def delete_roles(socket, role_ids) do
    if Support.permission_socket?(socket, "role:delete") do
      role_ids = Enum.filter(role_ids, &(String.trim(&1) != ""))

      result = Role.delete_roles(role_ids, authorization(socket, "role:delete"))

      case OperationAudit.record(result, socket, {"role", "delete"}, role_ids) do
        {:ok, _} ->
          {:noreply,
           OrganizationRoleReload.after_success(
             socket,
             "已删除 #{length(role_ids)} 个角色",
             "角色已删除，但列表刷新失败，请重试",
             selected_role_ids: [],
             role_form: Support.empty_role_form(),
             active_modal: nil,
             selected_role_id: "",
             selected_role_name: "",
             allocated_role_user_rows: [],
             unallocated_role_user_rows: [],
             role_user_totals: %{allocated: 0, unallocated: 0},
             role_user_feedback: nil
           )}

        error ->
          feedback =
            case error do
              {:error, reason} when reason in [:has_users, :protected_role] ->
                Feedback.role_delete_error(reason)

              _ ->
                Support.form_error(error)
            end

          {:noreply, assign(socket, role_feedback: feedback)}
      end
    else
      {:noreply, socket}
    end
  end

  defp authorization(socket, permission) do
    principal =
      socket.assigns.current_user
      |> Map.put(:permissions, List.wrap(socket.assigns[:permissions]))

    [authorization: %{principal: principal, permission: permission}]
  end
end
