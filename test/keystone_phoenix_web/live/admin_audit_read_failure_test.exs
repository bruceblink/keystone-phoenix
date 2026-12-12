defmodule KeystonePhoenixWeb.Live.AdminAuditReadFailureTest do
  use KeystonePhoenix.DataCase, async: false

  import KeystonePhoenixWeb.LiveAuthenticationTestSupport, only: [create_scoped_user: 0]

  alias KeystonePhoenix.Log
  alias KeystonePhoenix.Repo
  alias KeystonePhoenixWeb.Live.AdminEvents.Audit
  alias KeystonePhoenixWeb.Live.AdminEvents.AuditDeepLinks
  alias KeystonePhoenixWeb.Live.AdminEvents.System
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback
  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure
  alias KeystonePhoenixWeb.Live.AdminReadSupport

  test "individual log reads distinguish denied permission from empty authorized data" do
    {actor, _role} = create_scoped_user()
    socket = cached_socket(actor, [])

    assert {:error, :permission_denied} = AdminReadSupport.login_logs_page(socket)
    assert {:error, :permission_denied} = AdminReadSupport.operation_logs_page(socket)

    for kind <- [:login, :operation] do
      for {module, event, params} <- events(kind) do
        assert {:noreply, rejected} = module.handle_event(event, params, socket)
        assert_cleared(rejected, socket, kind, "permission_denied")
      end

      assert {:noreply, rejected} = restore(socket, kind)
      assert_cleared(rejected, socket, kind, "permission_denied")
    end
  end

  test "audit scope rejection invalidates only the requested list" do
    {actor, role} = create_scoped_user()
    Repo.update!(Ecto.Changeset.change(role, data_scope: "DEPARTMENT"))
    socket = cached_socket(actor, ["login-log:read", "operation-log:read"])

    for kind <- [:login, :operation] do
      for {module, event, params} <- events(kind) do
        assert {:noreply, rejected} = module.handle_event(event, params, socket)
        assert_cleared(rejected, socket, kind, "data_scope_denied")
      end

      assert {:noreply, rejected} = restore(socket, kind)
      assert_cleared(rejected, socket, kind, "data_scope_denied")
    end
  end

  test "combined refresh reloads allowed logs and independently clears the denied list" do
    {actor, _role} = create_scoped_user()
    username = "audit.read.#{Elixir.System.unique_integer([:positive])}"
    assert :ok = Log.record_login_event(username, 1, "fixture")

    assert {:ok, operation} =
             Log.create_operation_log(
               %{"requestModule" => "audit-fixture"},
               actor,
               "/audit",
               "GET"
             )

    socket = cached_socket(actor, ["login-log:read"])

    socket =
      Phoenix.Component.assign(socket,
        login_log_filter: %{"username" => username, "status" => "SUCCESS"}
      )

    assert {:noreply, login} = System.handle_event("refresh-logs", %{}, socket)
    assert [%{"username" => ^username}] = login.assigns.login_log_rows
    assert login.assigns.login_log_total == 1
    assert login.assigns.operation_log_rows == []
    assert login.assigns.operation_log_total == 0
    assert login.assigns.page_nums["operation-logs"] == 1
    assert login.assigns.log_feedback == nil

    socket = Phoenix.Component.assign(socket, permissions: ["operation-log:read"])

    assert {:noreply, restored} = System.handle_event("refresh-logs", %{}, socket)
    assert restored.assigns.login_log_rows == []
    assert restored.assigns.login_log_total == 0
    assert restored.assigns.page_nums["login-logs"] == 1

    assert Enum.any?(
             restored.assigns.operation_log_rows,
             &(&1["operationId"] == operation.operation_id)
           )

    assert restored.assigns.log_feedback == nil
  end

  test "ordinary failure retains the previous list and unavailable authorization clears it" do
    {actor, _role} = create_scoped_user()
    socket = cached_socket(actor, ["login-log:read", "operation-log:read"])

    for {kind, key} <- [login: :login_log_rows, operation: :operation_log_rows] do
      failed = ReadFailure.handle(socket, key, :log_feedback, :service_unavailable, "读取失败")
      assert failed.assigns[key] == socket.assigns[key]
      assert failed.assigns.page_nums == socket.assigns.page_nums

      rejected =
        ReadFailure.handle(socket, key, :log_feedback, :authorization_unavailable, "读取失败")

      assert_cleared(rejected, socket, kind, "service_unavailable")
    end
  end

  defp events(:login) do
    [
      {System, "refresh-login-logs", %{}},
      {Audit, "filter-login-logs", %{"loginUsername" => "fixture"}},
      {Audit, "paginate-login-logs", %{"page" => "3"}}
    ]
  end

  defp events(:operation) do
    [
      {System, "refresh-operation-logs", %{}},
      {Audit, "filter-operation-logs", %{"operationResource" => "fixture"}},
      {Audit, "paginate-operation-logs", %{"page" => "3"}}
    ]
  end

  defp restore(socket, :login), do: AuditDeepLinks.restore_login_logs_from_deep_link(socket)

  defp restore(socket, :operation),
    do: AuditDeepLinks.restore_operation_logs_from_deep_link(socket)

  defp assert_cleared(rejected, original, kind, code) do
    {rows, total, panel, other_rows, other_total, other_panel} =
      case kind do
        :login ->
          {:login_log_rows, :login_log_total, "login-logs", :operation_log_rows,
           :operation_log_total, "operation-logs"}

        :operation ->
          {:operation_log_rows, :operation_log_total, "operation-logs", :login_log_rows,
           :login_log_total, "login-logs"}
      end

    assert rejected.assigns[rows] == []
    assert rejected.assigns[total] == 0
    assert rejected.assigns.page_nums[panel] == 1
    assert rejected.assigns[other_rows] == original.assigns[other_rows]
    assert rejected.assigns[other_total] == original.assigns[other_total]
    assert rejected.assigns.page_nums[other_panel] == original.assigns.page_nums[other_panel]
    assert Feedback.code(rejected.assigns.log_feedback) == code
  end

  defp cached_socket(actor, permissions) do
    %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: actor,
        permissions: permissions,
        login_log_rows: [%{"infoId" => "old-login"}],
        login_log_total: 4,
        operation_log_rows: [%{"operationId" => "old-operation"}],
        operation_log_total: 5,
        login_log_filter: %{"username" => "", "status" => ""},
        operation_log_filter: %{
          "actor" => actor.username,
          "action" => "",
          "resource" => "audit-fixture"
        },
        page_nums: %{"login-logs" => 2, "operation-logs" => 2},
        page_sizes: %{"login-logs" => 20, "operation-logs" => 20}
      }
    }
  end
end
