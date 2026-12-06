defmodule KeystonePhoenixWeb.Live.LoginPanelNavigation do
  @moduledoc "按当前会话权限选择面板并恢复安全的页面深链接。"

  import Phoenix.Component, only: [assign: 2]

  alias KeystonePhoenixWeb.Live.AdminEvents.AccountsDeepLinks
  alias KeystonePhoenixWeb.Live.AdminEvents.Accounts, as: AccountsEvents
  alias KeystonePhoenixWeb.Live.AdminEvents.AuditDeepLinks
  alias KeystonePhoenixWeb.Live.AdminEvents.OrganizationDeepLinks
  alias KeystonePhoenixWeb.Live.AdminEvents.OperationsDeepLinks
  alias KeystonePhoenixWeb.Live.AdminEvents.Operations, as: OperationsEvents
  alias KeystonePhoenixWeb.Live.AdminEvents.Security, as: SecurityEvents
  alias KeystonePhoenixWeb.Live.AdminEvents.System, as: SystemEvents
  alias KeystonePhoenixWeb.Live.AdminEvents.ApiKeyExpiryTimer
  alias KeystonePhoenixWeb.Live.AdminPages.FilterNavigation
  alias KeystonePhoenixWeb.Live.AdminPages.Navigation
  alias KeystonePhoenixWeb.Live.AdminPages.Pagination
  alias KeystonePhoenixWeb.Live.AdminSupport
  alias KeystonePhoenixWeb.Live.MonitorSupport
  alias KeystonePhoenixWeb.LiveViewSessionController

  @click_panels ~w(overview dashboard depts posts roles menus api-keys notices logs login-logs operation-logs users configs dicts jobs job-logs profile monitor)

  @doc "通过侧栏切换授权面板，并保留各页现有的筛选和刷新行为。"
  def show_panel(%{"panel" => panel}, socket) when panel in @click_panels do
    panel = Navigation.normalize_panel(panel)

    if AdminSupport.panel_allowed?(socket, panel) do
      socket
      |> select_panel(panel)
      |> assign(sidebar_open: false)
      |> open_panel(panel)
    else
      {:noreply, socket}
    end
  end

  def show_panel(_params, socket), do: {:noreply, socket}

  defp open_panel(socket, "monitor") do
    page_nums = Map.put(socket.assigns.page_nums, "online-users", 1)
    restore_panel(assign(socket, page_nums: page_nums), "monitor")
  end

  defp open_panel(socket, panel) when panel in ["login-logs", "operation-logs", "notices"],
    do: SystemEvents.handle_event("refresh-#{panel}", %{}, socket)

  defp open_panel(socket, "jobs"), do: OperationsEvents.handle_event("refresh-jobs", %{}, socket)

  defp open_panel(socket, "users") do
    AccountsEvents.handle_event(
      "filter-users",
      %{
        "username" => socket.assigns[:user_query],
        "displayName" => socket.assigns[:user_display_name_query]
      },
      socket
    )
  end

  defp open_panel(socket, panel) when panel in ["profile", "api-keys"],
    do: restore_panel(socket, panel)

  defp open_panel(socket, _panel), do: {:noreply, socket}

  # 已登录的 URL 只能选择当前会话可访问的面板；拒绝时清除原查询条件。
  def handle_params(params, uri, socket) do
    requested_panel = Navigation.panel_for_path(uri)
    panel = Navigation.authorized_panel(socket.assigns.panel_access, requested_panel)
    socket = assign(socket, current_uri: uri)

    if panel == requested_panel do
      if socket.assigns.active_panel == panel and route_state_matches?(socket, panel, params),
        do: {:noreply, socket},
        else: activate_panel(socket, panel, params)
    else
      activate_and_redirect(socket, panel, uri)
    end
  end

  @doc "新登录保存浏览器会话，并恢复原深链接或安排 ForgeLab 回调。"
  def after_login(
        {:noreply, %{assigns: %{current_user: user}} = socket},
        %{assigns: %{current_user: nil}}
      )
      when is_map(user) do
    uri = socket.assigns.current_uri
    params = URI.parse(uri).query |> then(&URI.decode_query(&1 || ""))
    credential = LiveViewSessionController.cookie_exchange(socket, socket.assigns.refresh_token)
    payload = %{"refreshToken" => credential}

    case forgelab_bridge_path(params["forgelab_origin"]) do
      {:ok, path} ->
        # 此路径由浏览器在 Cookie 保存成功后打开。
        {:noreply, persist_session(socket, Map.put(payload, "returnTo", path))}

      :error ->
        socket |> persist_session(payload) |> restore_after_login(uri, params)
    end
  end

  def after_login(result, _previous_socket), do: result

  defp persist_session(socket, payload),
    do:
      Phoenix.LiveView.push_event(socket, "persist-liveview-session", payload, dispatch: :before)

  # 登录窗口只接受配置中登记的来源，回调地址始终是本站路径。
  defp forgelab_bridge_path(origin) do
    allowed_origins = Application.get_env(:keystone_phoenix, :cors_allowed_origins, [])

    if is_binary(origin) and origin in allowed_origins,
      do: {:ok, "/forgelab/session?" <> URI.encode_query(%{"target_origin" => origin})},
      else: :error
  end

  # 默认首页和无权地址回到第一个可访问面板。
  defp restore_after_login(socket, uri, params) do
    requested_panel = Navigation.panel_for_path(uri)
    panel = Navigation.authorized_panel(socket.assigns.panel_access, requested_panel)

    if panel == requested_panel do
      socket
      |> assign(current_uri: uri)
      |> activate_panel(panel, params)
    else
      activate_and_redirect(socket, panel, uri)
    end
  end

  # 常规面板操作已完成读取；匹配 URL 状态时只同步地址，避免重读覆盖反馈。
  defp route_state_matches?(socket, panel, params) do
    route_assigns = FilterNavigation.assigns(panel, params)

    candidate =
      socket
      |> assign(route_assigns)
      |> FilterNavigation.apply_page(panel, params)

    Enum.all?(route_assigns, fn {key, value} -> socket.assigns[key] == value end) and
      candidate.assigns.page_nums == socket.assigns.page_nums and
      route_page_valid?(socket, panel)
  end

  # 分页事件也需保护越界页；越界地址仍由完整恢复路径校正到有效页。
  defp route_page_valid?(socket, "users"),
    do: page_valid?(socket, "users", :user_total)

  defp route_page_valid?(socket, "login-logs"),
    do: page_valid?(socket, "login-logs", :login_log_total)

  defp route_page_valid?(socket, "operation-logs"),
    do: page_valid?(socket, "operation-logs", :operation_log_total)

  defp route_page_valid?(_socket, _panel), do: true

  defp page_valid?(socket, panel, total_key) do
    page = get_in(socket.assigns, [:page_nums, panel]) || 1
    size = get_in(socket.assigns, [:page_sizes, panel]) || 20
    page <= Pagination.page_count(Map.get(socket.assigns, total_key, 0), size)
  end

  # 拒绝深链接时打开默认授权页面，再清理 URL 中的原查询条件。
  defp activate_and_redirect(socket, panel, uri) do
    {:noreply, socket} =
      socket
      |> assign(current_uri: uri)
      |> activate_panel(panel, %{})

    {:noreply, Phoenix.LiveView.push_patch(socket, to: Navigation.panel_path(panel))}
  end

  # 已授权的深链接加载必要状态；其他页面使用登录时按权限读取的数据。
  defp activate_panel(socket, panel, params) do
    socket =
      socket
      |> select_panel(panel)
      |> assign(FilterNavigation.assigns(panel, params))
      |> FilterNavigation.apply_page(panel, params)

    restore_panel(socket, panel)
  end

  # 切换面板时取消上个面板的独立后台工作。
  defp select_panel(socket, panel) do
    socket
    |> ApiKeyExpiryTimer.cancel()
    |> MonitorSupport.cancel_load()
    |> assign(active_panel: panel)
  end

  defp restore_panel(socket, "monitor"), do: {:noreply, MonitorSupport.assign_monitor(socket)}

  defp restore_panel(socket, "jobs"),
    do: OperationsDeepLinks.restore_jobs_from_deep_link(socket)

  defp restore_panel(socket, "users"),
    do: AccountsDeepLinks.restore_users_from_deep_link(socket)

  defp restore_panel(socket, "menus"),
    do: OrganizationDeepLinks.restore_menus_from_deep_link(socket)

  defp restore_panel(socket, "depts"),
    do: OrganizationDeepLinks.restore_departments_from_deep_link(socket)

  defp restore_panel(socket, "login-logs"),
    do: AuditDeepLinks.restore_login_logs_from_deep_link(socket)

  defp restore_panel(socket, "operation-logs"),
    do: AuditDeepLinks.restore_operation_logs_from_deep_link(socket)

  defp restore_panel(socket, "api-keys") do
    SecurityEvents.handle_event(
      "refresh-api-keys",
      %{},
      assign(socket, issued_api_key: nil)
    )
  end

  defp restore_panel(socket, "profile"),
    do: {:noreply, AdminSupport.assign_profile(socket)}

  defp restore_panel(socket, panel) do
    OperationsEvents.restore_selected_job_if_needed(socket, panel)
  end
end
