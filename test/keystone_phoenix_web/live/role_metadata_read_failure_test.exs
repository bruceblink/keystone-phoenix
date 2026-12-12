defmodule KeystonePhoenixWeb.Live.RoleMetadataReadFailureTest do
  use KeystonePhoenix.DataCase, async: false

  import KeystonePhoenixWeb.LiveAuthenticationTestSupport, only: [create_scoped_user: 0]

  alias KeystonePhoenix.Role
  alias KeystonePhoenixWeb.Live.AdminEvents.OrganizationRoleEditor
  alias KeystonePhoenixWeb.Live.AdminEvents.OrganizationRolePermissions
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback

  test "role editor clears a denied menu directory without blocking authorized role details" do
    {actor, role} = create_scoped_user()
    socket = cached_socket(actor, role, "ALL")

    assert {:noreply, updated} =
             OrganizationRoleEditor.handle_event(
               "edit-role",
               %{"role-id" => role.role_id},
               socket
             )

    assert updated.assigns.menu_rows == []
    assert updated.assigns.menu_role_codes == []
    assert Feedback.code(updated.assigns.menu_feedback) == "permission_denied"
    assert updated.assigns.role_form["roleId"] == role.role_id
    assert updated.assigns.active_modal == "role"
    assert updated.assigns.role_feedback == nil
  end

  test "role permission read denial clears the cached directory and disabled editor" do
    {actor, role} = create_scoped_user()
    socket = cached_socket(actor, role, "DEPARTMENT")

    assert {:noreply, rejected} =
             OrganizationRolePermissions.handle_event(
               "open-role-permissions",
               %{"role-id" => role.role_id},
               socket
             )

    assert rejected.assigns.role_rows == []
    assert rejected.assigns.role_page_rows == []
    assert rejected.assigns.role_total == 0
    assert rejected.assigns.role_permissions_form["roleId"] == ""
    assert rejected.assigns.role_permissions_form["loaded"] == false
    assert rejected.assigns.active_modal == nil
    assert Feedback.code(rejected.assigns.role_permissions_feedback) == "data_scope_denied"
    assert rejected.assigns.menu_rows == socket.assigns.menu_rows
  end

  defp cached_socket(actor, role, scope) do
    row = Role.role_to_map(role)

    %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: %{user_id: actor.user_id, data_scope: scope},
        permissions: ["role:read", "role:manage", "role:update"],
        role_rows: [row],
        role_page_rows: [row],
        role_total: 1,
        role_form: row,
        role_permissions_form: %{"roleId" => role.role_id, "loaded" => true},
        active_modal: "role-permissions",
        menu_rows: [%{"menuId" => "old"}],
        menu_role_codes: ["old"],
        page_nums: %{"roles" => 3}
      }
    }
  end
end
