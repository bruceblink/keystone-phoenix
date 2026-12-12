defmodule KeystonePhoenixWeb.Live.AdminListReadFailureTest do
  use KeystonePhoenix.DataCase, async: false

  import KeystonePhoenixWeb.LiveAuthenticationTestSupport, only: [create_scoped_user: 0]

  alias KeystonePhoenix.Repo
  alias KeystonePhoenixWeb.Live.AdminEvents.AccountsPagination
  alias KeystonePhoenixWeb.Live.AdminEvents.OrganizationPosts
  alias KeystonePhoenixWeb.Live.AdminEvents.OrganizationRolePagination
  alias KeystonePhoenixWeb.Live.AdminEvents.OrganizationRoleReload
  alias KeystonePhoenixWeb.Live.AdminPages.AccountReload
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback
  alias KeystonePhoenixWeb.Live.AdminPages.Forms
  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure
  alias KeystonePhoenixWeb.Live.AdminPages.Reload
  alias KeystonePhoenixWeb.Live.AdminReadSupport

  test "explicit authorization failures clear caches and unrelated panels stay intact" do
    socket = cached_socket(%{}, [])

    for {reason, code} <- [
          {:permission_denied, "permission_denied"},
          {:data_scope_denied, "data_scope_denied"},
          {:authorization_required, "permission_denied"},
          {:authorization_unavailable, "service_unavailable"}
        ] do
      rejected = ReadFailure.handle(socket, :user_rows, :user_feedback, reason, "读取失败")
      assert rejected.assigns.user_rows == []
      assert rejected.assigns.user_total == 0
      assert rejected.assigns.selected_user_ids == []
      assert rejected.assigns.user_form == Forms.empty_user_form()
      assert rejected.assigns.active_modal == nil
      assert rejected.assigns.page_nums["users"] == 1
      assert rejected.assigns.post_rows == socket.assigns.post_rows
      assert Feedback.code(rejected.assigns.user_feedback) == code
    end
  end

  test "real read boundaries reject cached user, organization, and role lists" do
    {actor, role} = create_scoped_user()
    Repo.update!(Ecto.Changeset.change(role, data_scope: "DEPARTMENT"))

    socket = cached_socket(actor, ~w(role:read menu:read post:read))

    assert {:noreply, rejected} = AccountsPagination.paginate(%{"page" => "2"}, socket)
    assert rejected.assigns.user_rows == []
    assert rejected.assigns.user_total == 0
    assert Feedback.code(rejected.assigns.user_feedback) == "permission_denied"

    dept =
      Reload.refresh(
        socket,
        &AdminReadSupport.departments/1,
        :dept_rows,
        :dept_feedback,
        "读取失败"
      )

    assert dept.assigns.dept_rows == []
    assert dept.assigns.dept_form == Forms.empty_dept_form()
    assert Feedback.code(dept.assigns.dept_feedback) == "permission_denied"

    menu =
      Reload.after_success(
        socket,
        &AdminReadSupport.menus/1,
        :menu_rows,
        :menu_feedback,
        "保存成功",
        "读取失败"
      )

    assert menu.assigns.menu_rows == []
    assert menu.assigns.menu_role_codes == []
    assert Feedback.code(menu.assigns.menu_feedback) == "data_scope_denied"

    post = OrganizationPosts.refresh(socket, 2, "岗位已创建")
    assert post.assigns.post_rows == []
    assert post.assigns.post_total == 0
    assert post.assigns.page_nums["posts"] == 1
    assert Feedback.code(post.assigns.post_feedback) == "data_scope_denied"
    assert Feedback.message(post.assigns.post_feedback) =~ "已清空旧列表"

    for rejected <- [
          OrganizationRolePagination.refresh(socket, 2),
          OrganizationRoleReload.after_success(socket, "保存成功", "读取失败"),
          AccountReload.after_user_write(socket, "刷新成功")
        ] do
      assert rejected.assigns.role_rows == []
      assert rejected.assigns.role_page_rows == []
      assert rejected.assigns.role_total == 0
      assert rejected.assigns.selected_role_ids == []
      assert rejected.assigns.selected_role_id == ""
      assert rejected.assigns.allocated_role_user_rows == []
      assert rejected.assigns.unallocated_role_user_rows == []
      assert rejected.assigns.role_user_totals == %{allocated: 0, unallocated: 0}
      assert rejected.assigns.page_nums["roles"] == 1
      assert rejected.assigns.page_nums["role-users-allocated"] == 1
      assert rejected.assigns.page_nums["role-users-unallocated"] == 1
      assert rejected.assigns.role_permissions_form["loaded"] == false
      assert Feedback.code(rejected.assigns.role_directory_feedback) == "data_scope_denied"
    end
  end

  test "role directory and page recover together after an authorized retry" do
    {actor, role} = create_scoped_user()
    socket = cached_socket(actor, ["role:read"])

    rejected =
      socket
      |> Phoenix.Component.assign(permissions: [], active_modal: "role-permissions")
      |> OrganizationRolePagination.refresh(2)

    assert rejected.assigns.role_rows == []
    assert rejected.assigns.active_modal == nil
    assert rejected.assigns.role_permissions_form["loaded"] == false
    assert Feedback.code(rejected.assigns.role_directory_feedback) == "permission_denied"

    authorized = Phoenix.Component.assign(rejected, permissions: ["role:read"])

    # A successful incidental directory read during a user write is not an explicit retry.
    assert {:ok, rows} = AdminReadSupport.roles(authorized)
    assert Enum.any?(rows, &(&1["roleId"] == role.role_id))

    preserved = AccountReload.after_user_write(authorized, "刷新成功")
    assert preserved.assigns.role_rows == []
    assert preserved.assigns.role_page_rows == []
    assert preserved.assigns.role_directory_feedback == rejected.assigns.role_directory_feedback

    restored = OrganizationRolePagination.refresh(preserved, 1)

    assert restored.assigns.role_directory_feedback == nil
    assert restored.assigns.role_feedback == nil
    assert restored.assigns.role_total > 0
    assert Enum.any?(restored.assigns.role_rows, &(&1["roleId"] == role.role_id))
    assert Enum.any?(restored.assigns.role_page_rows, &(&1["roleId"] == role.role_id))
  end

  test "transient reload keeps prior rows while successful empty reload replaces them" do
    socket = cached_socket(%{}, [])

    failed =
      Reload.after_success(
        socket,
        fn _ -> {:error, :service_unavailable} end,
        :dept_rows,
        :dept_feedback,
        "保存成功",
        "保存成功，但读取失败"
      )

    assert failed.assigns.dept_rows == socket.assigns.dept_rows
    assert failed.assigns.page_nums == socket.assigns.page_nums
    assert Feedback.code(failed.assigns.dept_feedback) == "service_unavailable"

    success =
      Reload.refresh(
        failed,
        fn _ -> {:ok, []} end,
        :dept_rows,
        :dept_feedback,
        "读取失败"
      )

    assert success.assigns.dept_rows == []
    assert success.assigns.dept_feedback == nil
  end

  defp cached_socket(actor, permissions) do
    %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: actor,
        permissions: permissions,
        active_modal: "user",
        user_rows: [%{"userId" => "old-user"}],
        user_total: 4,
        user_form: %{"userId" => "old-user"},
        selected_user_ids: ["old-user"],
        dept_rows: [%{"deptId" => "old-dept"}],
        dept_form: %{"deptId" => "old-dept"},
        menu_rows: [%{"menuId" => "old-menu"}],
        menu_role_codes: ["old-role"],
        post_rows: [%{"postId" => "old-post"}],
        post_total: 4,
        role_rows: [%{"roleId" => "old-role"}],
        role_page_rows: [%{"roleId" => "old-role"}],
        role_total: 4,
        selected_role_ids: ["old-role"],
        selected_role_id: "old-role",
        selected_role_name: "旧角色",
        allocated_role_user_rows: [%{"userId" => "old-member"}],
        unallocated_role_user_rows: [%{"userId" => "old-candidate"}],
        role_user_totals: %{allocated: 4, unallocated: 4},
        role_permissions_form: %{"loaded" => true},
        page_sizes: %{"users" => 20, "posts" => 20, "roles" => 20},
        page_nums: %{
          "users" => 2,
          "posts" => 2,
          "roles" => 2,
          "role-users-allocated" => 2,
          "role-users-unallocated" => 2
        }
      }
    }
  end
end
