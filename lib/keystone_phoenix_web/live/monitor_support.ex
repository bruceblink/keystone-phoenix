defmodule KeystonePhoenixWeb.Live.MonitorSupport do
  @moduledoc "按资源更新监控数据，并保留可重试的失败状态。"

  import Phoenix.Component, only: [assign: 2, assign: 3]
  import Phoenix.LiveView, only: [put_private: 3, start_async: 3]

  require Logger

  alias KeystonePhoenix.Authz.Principal
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback
  alias KeystonePhoenixWeb.Live.AdminPages.MonitorSnapshot
  alias KeystonePhoenixWeb.Live.AdminSupport
  alias KeystonePhoenixWeb.Live.Authentication

  @visible_resources [:server, :network, :cache, :online_users]
  @resource_fields %{
    server: [server_info: :monitor_server_info],
    network: [network_status: :network_status],
    cache: [cache_info: :monitor_cache_info],
    online_users: [online_users: :online_user_rows, online_user_total: :online_user_total]
  }
  @resource_defaults %{
    server: [monitor_server_info: %{}],
    network: [network_status: %{}],
    cache: [monitor_cache_info: %{}],
    online_users: [online_user_rows: [], online_user_total: 0]
  }

  # 先显示监控页，再在一个后台任务中读取快照。刷新只保留最新一次请求。
  def assign_monitor(socket, feedback \\ nil, requested_page \\ nil) do
    permissions = socket.assigns.permissions
    page = requested_page || socket.assigns.page_nums["online-users"]
    size = socket.assigns.page_sizes["online-users"]
    options = AdminSupport.authorization_options(socket)
    request = :atomics.new(1, [])

    socket
    |> cancel_load()
    |> put_private(:monitor_request, request)
    |> assign(
      active_panel: "monitor",
      monitor_loading: true,
      monitor_initial_error: nil,
      monitor_feedback: feedback
    )
    |> start_async({:monitor_snapshot, request}, fn ->
      # 四项读取分别授权，同一次快照复用已读取的角色关联。
      options = update_in(options, [:authorization, :principal], &Principal.from_user/1)

      MonitorSnapshot.load(false, permissions, page, size, options, fn ->
        :atomics.get(request, 1) == 1
      end)
    end)
  end

  # 离开或退出时标记任务，等当前读取归还数据库连接后停止后续读取。
  def cancel_load(%{private: %{monitor_request: request}} = socket) when is_reference(request) do
    :atomics.put(request, 1, 1)
    socket |> put_private(:monitor_request, nil) |> assign(monitor_loading: false)
  end

  def cancel_load(socket), do: socket

  # 后台读取期间会话可能失效。回送快照前沿用 LiveView 的会话校验。
  def handle_snapshot(
        request,
        {:ok, %{resource_states: _states} = snapshot},
        %{private: %{monitor_request: request}, assigns: %{active_panel: "monitor"}} = socket
      )
      when is_reference(request) do
    socket = put_private(socket, :monitor_request, nil)

    case Authentication.guard_info(:monitor_snapshot, socket) do
      {:cont, socket} ->
        {:noreply, apply_monitor_snapshot(socket, snapshot, socket.assigns.monitor_feedback)}

      {:halt, socket} ->
        {:noreply, socket}
    end
  end

  def handle_snapshot(
        request,
        {:exit, _reason},
        %{private: %{monitor_request: request}, assigns: %{active_panel: "monitor"}} = socket
      )
      when is_reference(request) do
    Logger.warning("monitor snapshot task exited before completion")

    {:noreply,
     socket
     |> put_private(:monitor_request, nil)
     |> assign(
       monitor_loading: false,
       monitor_initial_error: Feedback.error(:service_unavailable, "监控快照暂不可用，请重试。")
     )}
  end

  def handle_snapshot(_request, _result, socket), do: {:noreply, socket}

  # 单项重试只更新对应资源，保留其他数据、权限和失败状态。
  def assign_monitor_resource(socket, resource, feedback \\ nil) do
    snapshot =
      MonitorSnapshot.load_resource(
        resource,
        false,
        List.wrap(socket.assigns[:permissions]),
        get_in(socket.assigns, [:page_nums, "online-users"]) || 1,
        get_in(socket.assigns, [:page_sizes, "online-users"]) || 50,
        AdminSupport.authorization_options(socket)
      )

    apply_monitor_snapshot(socket, snapshot, feedback)
  end

  # 按资源状态更新字段；失败时保留旧值，权限被拒绝时清空旧值。
  def apply_monitor_snapshot(socket, snapshot, feedback \\ nil) do
    socket =
      Enum.reduce(Map.keys(snapshot.resource_states), socket, fn resource, current ->
        apply_resource_result(current, resource, snapshot)
      end)

    socket
    |> assign(
      monitor_loading: false,
      monitor_initial_error: nil,
      monitor_feedback: feedback
    )
    |> assign_aggregate_status()
  end

  # 新数据替换旧值；初次失败显示错误，后续失败保留旧值并标记为过期。
  def apply_resource_result(socket, resource, snapshot) do
    state = get_in(snapshot, [:resource_states, resource])
    previous = get_in(socket.assigns, [:monitor_resource_states, resource])

    case state do
      %{status: :available} ->
        socket
        |> assign_resource_fields(resource, snapshot)
        |> commit_resource_page(resource, snapshot)
        |> put_resource_state(resource, state)

      %{status: :forbidden} ->
        socket
        |> invalidate_resource(resource)
        |> put_resource_state(resource, state)

      %{status: :unavailable, reason: :authorization_unavailable} ->
        socket
        |> invalidate_resource(resource)
        |> put_resource_state(resource, state)

      %{status: :unavailable} ->
        if previous && previous.status in [:available, :stale] do
          stale_state = %{
            state
            | status: :stale,
              message: "#{state.message}当前仍显示上一次成功数据。"
          }

          put_resource_state(socket, resource, stale_state)
        else
          socket
          |> assign_defaults(resource)
          |> put_resource_state(resource, state)
        end

      _other ->
        socket
    end
  end

  def access?(socket), do: AdminSupport.panel_allowed?(socket, "monitor")

  # 已打开的页面必须能处理撤权后的刷新；该条件不授予导航访问权限。
  def refresh_allowed?(socket) do
    access?(socket) or
      (socket.assigns[:active_panel] == "monitor" and is_map(socket.assigns[:current_user]))
  end

  defp commit_resource_page(socket, :online_users, %{online_users_page: page}) do
    pages = Map.put(socket.assigns[:page_nums] || %{}, "online-users", page)
    assign(socket, page_nums: pages)
  end

  defp commit_resource_page(socket, _resource, _snapshot), do: socket

  defp invalidate_resource(socket, :online_users) do
    pages = Map.put(socket.assigns[:page_nums] || %{}, "online-users", 1)
    socket |> assign_defaults(:online_users) |> assign(page_nums: pages)
  end

  defp invalidate_resource(socket, resource), do: assign_defaults(socket, resource)

  defp assign_resource_fields(socket, resource, snapshot) do
    Enum.reduce(Map.fetch!(@resource_fields, resource), socket, fn {source, target}, current ->
      assign(current, target, Map.fetch!(snapshot, source))
    end)
  end

  defp assign_defaults(socket, resource) do
    Enum.reduce(Map.fetch!(@resource_defaults, resource), socket, fn {target, value}, current ->
      assign(current, target, value)
    end)
  end

  defp put_resource_state(socket, resource, state) do
    states = Map.put(socket.assigns[:monitor_resource_states] || %{}, resource, state)
    assign(socket, monitor_resource_states: states)
  end

  defp assign_aggregate_status(socket) do
    states = socket.assigns.monitor_resource_states

    allowed_states =
      @visible_resources
      |> Enum.map(&Map.get(states, &1))
      |> Enum.reject(&is_nil/1)
      |> Enum.reject(&(&1.status == :forbidden))
      |> Enum.map(& &1.status)

    network_state = Map.get(states, :network)
    status = aggregate_status(allowed_states, network_state)
    assign(socket, monitor_overall_status: status)
  end

  defp aggregate_status([], _network), do: "PARTIAL"

  defp aggregate_status(statuses, network) when statuses != [] do
    cond do
      Enum.all?(statuses, &(&1 == :unavailable)) -> "OFFLINE"
      Enum.all?(statuses, &(&1 in [:unavailable, :stale])) -> "STALE"
      Enum.any?(statuses, &(&1 in [:unavailable, :stale])) -> "DEGRADED"
      network && network.status == :available -> "ONLINE"
      true -> "PARTIAL"
    end
  end
end
