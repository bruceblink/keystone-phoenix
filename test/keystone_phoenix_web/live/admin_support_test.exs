defmodule KeystonePhoenixWeb.Live.AdminSupportTest do
  use KeystonePhoenix.DataCase, async: true

  alias KeystonePhoenixWeb.Live.AdminSupport
  alias KeystonePhoenixWeb.Live.AdminReadSupport
  alias KeystonePhoenixWeb.Live.AdminPages.AccountReload
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback

  test "matches retained permissions and panel requirements" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{
        current_user: %{
          user_id: "00000000-0000-7000-8000-000000000001",
          data_scope: "ALL"
        },
        permissions: ["department:read", "operation-log:read"]
      }
    }

    assert AdminSupport.permission_socket?(socket, "department:read")
    refute AdminSupport.permission_socket?(socket, "department:create")
    assert AdminSupport.panel_allowed?(socket, "depts")
    assert AdminSupport.panel_allowed?(socket, "logs")
    refute AdminSupport.panel_allowed?(socket, "users")
  end

  test "panel visibility fails closed when the principal is absent" do
    access = AdminSupport.panel_access(["user:read"], nil)
    refute access["users"]
    refute access["profile"]
    refute access["overview"]

    allowed =
      AdminSupport.panel_access(
        ["user:read"],
        %{user_id: "00000000-0000-7000-8000-000000000001", data_scope: "ALL"}
      )

    assert allowed["users"]
  end

  test "permission snapshot without a canonical principal cannot authorize reads" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{current_user: %{}, permissions: ["user:read", "permission:manage"]}
    }

    refute AdminSupport.permission_socket?(socket, "user:read")
    assert AdminSupport.authorization_options(socket) == []
    refute AdminSupport.panel_allowed?(socket, "users")
  end

  test "permission managers do not bypass panel permission checks" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{current_user: %{}, permissions: ["permission:manage"]}
    }

    refute AdminSupport.panel_allowed?(socket, "users")
    assert AdminSupport.admin_socket?(socket)
  end

  test "preserves task read failures for LiveView feedback" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: %{user_id: Ecto.UUID.generate(), data_scope: "ALL"},
        permissions: []
      }
    }

    assert {:error, :permission_denied} = AdminSupport.load_jobs_for_socket_result(socket)

    feedback = AdminSupport.read_error_feedback(:permission_denied, "任务列表读取失败，请重试")
    assert KeystonePhoenixWeb.Live.AdminPages.Feedback.code(feedback) == "permission_denied"
    assert KeystonePhoenixWeb.Live.AdminPages.Feedback.message(feedback) == "任务列表读取失败，请重试"
  end

  test "preserves system panel read failures for LiveView feedback" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: %{user_id: Ecto.UUID.generate(), data_scope: "ALL"},
        permissions: []
      }
    }

    assert {:error, :permission_denied} = AdminSupport.load_notices_for_socket_result(socket)

    assert {:error, :permission_denied} =
             AdminSupport.load_dict_data_for_socket_result(socket, "system_status")

    assert {:error, :permission_denied} =
             AdminSupport.load_dictionary_for_socket_result(socket, "")
  end

  test "preserves organization post read failures for LiveView feedback" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: %{user_id: Ecto.UUID.generate(), data_scope: "ALL"},
        permissions: []
      }
    }

    assert {:error, :permission_denied} = AdminSupport.load_posts_for_socket_result(socket)
  end

  test "preserves organization role and menu read failures" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: %{user_id: Ecto.UUID.generate(), data_scope: "ALL"},
        permissions: []
      }
    }

    assert {:error, :permission_denied} = AdminReadSupport.roles(socket)
    assert {:error, :permission_denied} = AdminReadSupport.menus(socket)
  end

  test "preserves API Key read failures for LiveView feedback" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: %{"userId" => Ecto.UUID.generate()},
        permissions: []
      }
    }

    assert {:error, :permission_denied} = AdminSupport.load_api_keys_for_socket_result(socket)
  end

  test "account role reload clears old rows when read permission is denied" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: %{user_id: Ecto.UUID.generate(), data_scope: "ALL"},
        permissions: [],
        role_rows: [%{"roleId" => "existing"}]
      }
    }

    result = AccountReload.after_user_write(socket, "角色列表已刷新")
    assert result.assigns.role_rows == []
    assert result.assigns.role_page_rows == []
    assert result.assigns.role_total == 0
    assert result.assigns.page_nums["roles"] == 1
    assert result.assigns.page_nums["role-users-allocated"] == 1
    assert result.assigns.page_nums["role-users-unallocated"] == 1
    assert Feedback.code(result.assigns.role_feedback) == "permission_denied"
    assert Feedback.code(result.assigns.role_directory_feedback) == "permission_denied"
  end

  test "preserves config read failures for LiveView feedback" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: %{user_id: Ecto.UUID.generate(), data_scope: "ALL"},
        permissions: []
      }
    }

    assert {:error, :permission_denied} =
             AdminSupport.load_configs_for_socket_result(socket, %{"configKey" => "system"})
  end
end
