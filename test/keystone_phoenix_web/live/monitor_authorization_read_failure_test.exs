defmodule KeystonePhoenixWeb.Live.MonitorAuthorizationReadFailureTest do
  use KeystonePhoenix.DataCase, async: false

  import KeystonePhoenixWeb.LiveAuthenticationTestSupport, only: [create_scoped_user: 0]

  alias KeystonePhoenix.Repo
  alias KeystonePhoenixWeb.Live.AdminPages.MonitorSnapshot
  alias KeystonePhoenixWeb.Live.MonitorSupport

  @resources [:server, :network, :cache, :online_users]

  test "legacy admin flag and permission list never allow reads without a subject" do
    for resource <- @resources do
      result = MonitorSnapshot.load_resource(resource, true, ["permission:manage"], 3, 20)
      assert result.resource_states[resource].status == :forbidden
      assert result.resource_states[resource].reason == :authorization_required
    end
  end

  test "each resource independently requires exact permission and global session scope" do
    {actor, _role} = create_scoped_user()
    permissions = ["server:read", "cache:refresh", "online-session:read"]
    blocked = options(actor, "DEPARTMENT", permissions)
    snapshot = MonitorSnapshot.load(true, permissions, 3, 20, blocked, fn -> false end)

    for resource <- @resources do
      assert snapshot.resource_states[resource].status == :forbidden
      assert snapshot.resource_states[resource].reason == :data_scope_denied
    end

    allowed = options(actor, "ALL", ["server:read"])
    snapshot = MonitorSnapshot.load(true, permissions, 3, 20, allowed, fn -> false end)

    assert snapshot.resource_states.server.status == :available
    assert snapshot.resource_states.network.status == :available
    assert snapshot.resource_states.cache.reason == :permission_denied
    assert snapshot.resource_states.online_users.reason == :permission_denied

    updated = MonitorSupport.apply_monitor_snapshot(cached_socket(actor), snapshot)
    assert updated.assigns.monitor_server_info != %{}
    assert updated.assigns.network_status != %{}
    assert updated.assigns.monitor_cache_info == %{}
    assert updated.assigns.online_user_rows == []
    assert updated.assigns.online_user_total == 0
    assert updated.assigns.page_nums["online-users"] == 1
    assert updated.assigns.page_nums["configs"] == 3
  end

  test "authorization storage failure clears old data instead of marking it stale" do
    {actor, role} = create_scoped_user()

    authorization = [
      authorization: %{
        principal: %{user_id: actor.user_id, role_id: role.role_id, data_scope: "ALL"}
      }
    ]

    Repo.query!("ALTER TABLE sys_role_permission RENAME TO sys_role_permission_unavailable")

    try do
      snapshot = MonitorSnapshot.load_resource(:cache, true, [], 1, 20, authorization)
      assert snapshot.resource_states.cache.status == :unavailable
      assert snapshot.resource_states.cache.reason == :authorization_unavailable

      socket = cached_socket(actor)
      rejected = MonitorSupport.apply_monitor_snapshot(socket, snapshot)
      assert rejected.assigns.monitor_cache_info == %{}
      assert rejected.assigns.monitor_resource_states.cache.status == :unavailable
      assert rejected.assigns.monitor_server_info == socket.assigns.monitor_server_info
      assert rejected.assigns.online_user_rows == socket.assigns.online_user_rows
    after
      Repo.query!("ALTER TABLE sys_role_permission_unavailable RENAME TO sys_role_permission")
    end
  end

  test "online session page only commits on success and resets after authorization failure" do
    {actor, _role} = create_scoped_user()
    socket = cached_socket(actor)

    failed =
      MonitorSupport.apply_monitor_snapshot(socket, %{
        resource_states: %{online_users: %{status: :unavailable, message: "读取失败"}}
      })

    assert failed.assigns.monitor_resource_states.online_users.status == :stale
    assert failed.assigns.online_user_rows == socket.assigns.online_user_rows
    assert failed.assigns.page_nums == socket.assigns.page_nums

    denied =
      MonitorSupport.apply_monitor_snapshot(failed, %{
        resource_states: %{
          online_users: %{
            status: :unavailable,
            reason: :authorization_unavailable,
            message: "授权暂不可用"
          }
        }
      })

    assert denied.assigns.online_user_rows == []
    assert denied.assigns.online_user_total == 0
    assert denied.assigns.page_nums["online-users"] == 1
    assert denied.assigns.monitor_resource_states.online_users.status == :unavailable
    assert denied.assigns.monitor_cache_info == socket.assigns.monitor_cache_info

    authorization = options(actor, "ALL", ["online-session:read"])
    snapshot = MonitorSnapshot.load_resource(:online_users, false, [], 2, 20, authorization)
    assert snapshot.resource_states.online_users.status == :available

    restored = MonitorSupport.apply_monitor_snapshot(denied, snapshot)
    assert restored.assigns.page_nums["online-users"] == 2
    assert restored.assigns.monitor_resource_states.online_users.status == :available
    assert restored.assigns.monitor_cache_info == socket.assigns.monitor_cache_info
  end

  test "nil, stale and off-panel snapshot messages cannot update the current socket" do
    {actor, _role} = create_scoped_user()
    socket = cached_socket(actor)
    snapshot = %{resource_states: %{server: %{status: :forbidden, message: "拒绝"}}}
    assert {:noreply, ^socket} = MonitorSupport.handle_snapshot(nil, {:ok, snapshot}, socket)

    request = :atomics.new(1, [])
    pending = %{socket | private: Map.put(socket.private, :monitor_request, request)}

    assert {:noreply, ^pending} =
             MonitorSupport.handle_snapshot(make_ref(), {:ok, snapshot}, pending)

    other_panel = Phoenix.Component.assign(pending, active_panel: "profile")

    assert {:noreply, ^other_panel} =
             MonitorSupport.handle_snapshot(request, {:ok, snapshot}, other_panel)
  end

  defp options(actor, scope, permissions) do
    [
      authorization: %{
        principal: %{user_id: actor.user_id, data_scope: scope, permissions: permissions}
      }
    ]
  end

  defp cached_socket(actor) do
    %Phoenix.LiveView.Socket{
      private: %{monitor_request: nil},
      assigns: %{
        __changed__: %{},
        current_user: actor,
        active_panel: "monitor",
        permissions: [],
        monitor_server_info: %{"systemInfo" => %{"computerName" => "old"}},
        network_status: %{"status" => "ONLINE"},
        monitor_cache_info: %{"activeSessions" => 4},
        online_user_rows: [%{"username" => "old"}],
        online_user_total: 5,
        monitor_resource_states: Map.new(@resources, &{&1, %{status: :available, message: nil}}),
        page_nums: %{"online-users" => 3, "configs" => 3},
        page_sizes: %{"online-users" => 20}
      }
    }
  end
end
