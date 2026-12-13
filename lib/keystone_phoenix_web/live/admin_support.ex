defmodule KeystonePhoenixWeb.Live.AdminSupport do
  @moduledoc "Shared dashboard loading, form defaults, and authorization helpers."
  import Phoenix.Component, only: [assign: 2]
  alias KeystonePhoenix.Auth.ApiKey
  alias KeystonePhoenix.Authz
  alias KeystonePhoenix.Authz.Command
  alias KeystonePhoenix.Authz.Principal
  alias KeystonePhoenix.Identity
  alias KeystonePhoenix.Config
  alias KeystonePhoenix.Dictionary
  alias KeystonePhoenix.Excel
  alias KeystonePhoenix.Job
  alias KeystonePhoenix.Notice
  alias KeystonePhoenix.Post
  alias KeystonePhoenixWeb.Live.AdminPages.Forms
  alias KeystonePhoenixWeb.Live.AdminPages.OrganizationData
  alias KeystonePhoenixWeb.Live.AdminPages.RoleDirectory
  alias KeystonePhoenixWeb.Live.AdminPages.Pagination
  alias KeystonePhoenix.User
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback
  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure
  alias KeystonePhoenixWeb.Live.AdminReadSupport
  alias KeystonePhoenixWeb.Live.MonitorSupport
  # 个人资料读取失败使用稳定错误码。
  @profile_unavailable_feedback Feedback.error(:service_unavailable, "个人资料暂不可用")

  @panel_permissions %{
    "depts" => ["department:read"],
    "posts" => ["post:read"],
    "roles" => ["role:read"],
    "menus" => ["menu:read"],
    "api-keys" => ["api-key:read"],
    "users" => ["user:read"],
    "configs" => ["config:read"],
    "dicts" => ["dictionary:read"],
    "notices" => ["notice:read"],
    "logs" => ["login-log:read", "operation-log:read"],
    "login-logs" => ["login-log:read"],
    "operation-logs" => ["operation-log:read"],
    "jobs" => ["job:read"],
    "job-logs" => ["job:read"],
    "monitor" => ["cache:refresh", "server:read", "online-session:read", "audit:read"]
  }

  @panel_resources %{
    "posts" => :post,
    "roles" => :role,
    "menus" => :menu,
    "api-keys" => :api_key,
    "configs" => :config,
    "dicts" => :dictionary,
    "notices" => :notice,
    "logs" => :audit,
    "login-logs" => :audit,
    "operation-logs" => :audit,
    "jobs" => :job,
    "job-logs" => :job,
    "monitor" => :session
  }

  def empty_dashboard,
    do: %{
      user_rows: [],
      dept_rows: [],
      post_rows: [],
      role_rows: [],
      role_directory_feedback: nil,
      selected_role_ids: [],
      selected_role_id: "",
      selected_role_name: "",
      allocated_role_user_rows: [],
      unallocated_role_user_rows: [],
      role_user_totals: %{allocated: 0, unallocated: 0},
      role_user_feedback: nil,
      menu_rows: [],
      notice_rows: [],
      selected_notice_ids: [],
      notice_filter: %{"title" => "", "published" => "all"},
      config_rows: [],
      dict_type_rows: [],
      dict_data_rows: [],
      selected_dict_type: "",
      job_rows: [],
      job_log_rows: []
    }

  @doc "Loads only list data granted to the current LiveView principal."
  def load_dashboard_for_permissions(user, permissions)
      when is_map(user) and is_list(permissions) do
    principal = Map.put(user, :permissions, permissions)
    access = panel_access(permissions, principal)
    dashboard = empty_dashboard()
    options = [authorization: %{principal: principal}]
    dictionary = if access["dicts"], do: load_dictionary("", options), else: empty_dictionary()

    role_scope_allowed =
      Identity.canonical?(Principal.scope_subject_id(principal)) and
        Authz.resource_scope_allowed?(principal, :role)

    role_directory =
      if role_scope_allowed and "role:read" in permissions,
        do: RoleDirectory.load(options),
        else: RoleDirectory.empty()

    dashboard
    |> Map.put(:dept_rows, if(access["depts"], do: load_depts_for_user(principal), else: []))
    |> Map.put(:post_rows, if(access["posts"], do: load_posts(options), else: []))
    |> Map.put(:role_rows, role_directory.rows)
    |> Map.put(:role_directory_feedback, role_directory.feedback)
    |> Map.put(:role_scope_allowed, role_scope_allowed)
    |> Map.put(:menu_rows, if(access["menus"], do: load_menus(options), else: []))
    |> Map.put(:user_rows, if(access["users"], do: load_users_for_user(principal), else: []))
    |> Map.put(:config_rows, if(access["configs"], do: load_configs(options), else: []))
    |> Map.put(:dict_type_rows, dictionary.types)
    |> Map.put(:dict_data_rows, dictionary.data)
    |> Map.put(:selected_dict_type, dictionary.selected)
    |> Map.put(:notice_rows, if(access["notices"], do: load_notices(options), else: []))
    |> Map.put(:job_rows, if(access["jobs"], do: load_jobs(options), else: []))
    |> Map.put(:job_log_rows, if(access["job-logs"], do: load_job_logs(options), else: []))
  end

  def load_dashboard_for_permissions(_user, _permissions), do: empty_dashboard()

  @doc "Returns panel visibility for a permission list."
  def panel_access(permissions, user) when is_list(permissions) and is_map(user) do
    if Identity.canonical?(Principal.scope_subject_id(user)) do
      Enum.into(@panel_permissions, %{}, fn {panel, required} ->
        {panel,
         Enum.any?(required, &(&1 in permissions)) and
           scope_panel_allowed?(user, panel, permissions)}
      end)
      |> Map.put("overview", true)
      |> Map.put("profile", true)
    else
      denied_panel_access()
    end
  end

  def panel_access(_permissions, _user), do: denied_panel_access()

  defp denied_panel_access do
    Enum.into(@panel_permissions, %{}, fn {panel, _required} -> {panel, false} end)
    |> Map.put("overview", false)
    |> Map.put("profile", false)
  end

  def load_users_for_user(user, params \\ %{})

  def load_users_for_user(user, params) when is_map(user) and is_map(params) do
    if Identity.canonical?(Principal.scope_subject_id(user)) and Authz.allowed?(user, "user:read"),
      do: load_user_rows(user, params),
      else: []
  end

  def load_users_for_user(_user, _params), do: []

  def load_users_for_socket(socket, params \\ %{}) do
    case AdminReadSupport.users(socket, params) do
      {:ok, rows} -> rows
      {:error, _reason} -> []
    end
  end

  def load_users_for_socket_result(socket, params \\ %{}),
    do: AdminReadSupport.users_page(socket, params)

  def load_api_keys_for_socket(socket) do
    case ApiKey.list(current_user_id(socket), authorization_options(socket)) do
      {:ok, rows} -> rows
      _ -> []
    end
  end

  @doc "读取 API Key 元数据并保留失败结果，供 LiveView 刷新反馈使用。"
  def load_api_keys_for_socket_result(socket), do: AdminReadSupport.api_keys(socket)

  def load_posts(options) when is_list(options) and options != [],
    do: load_authorized(&Post.list_posts/2, options)

  def load_posts(_options), do: []
  def load_posts_for_socket(socket), do: load_posts(authorization_options(socket))

  @doc "读取岗位列表并保留失败结果，供 LiveView 刷新反馈使用。"
  def load_posts_for_socket_result(socket), do: AdminReadSupport.posts(socket)

  def load_configs(options) when is_list(options) and options != [],
    do: load_authorized(&Config.list_configs/2, options)

  def load_configs(_options), do: []

  def load_configs_for_socket(socket), do: load_configs(authorization_options(socket))

  @doc "读取系统配置并保留失败结果，供 LiveView 刷新反馈使用。"
  def load_configs_for_socket_result(socket, params \\ %{}),
    do: AdminReadSupport.configs(socket, params)

  def load_jobs(options) when is_list(options) and options != [],
    do: load_authorized(&Job.list_jobs/2, options)

  def load_jobs(_options), do: []
  def load_jobs_for_socket(socket), do: load_jobs(authorization_options(socket))

  def load_jobs_for_socket_result(socket), do: AdminReadSupport.jobs(socket)

  def load_job_logs(options) when is_list(options) and options != [],
    do: load_authorized(&Job.list_job_logs/2, options)

  def load_job_logs(_options), do: []

  def load_job_logs_for_socket(socket), do: load_job_logs(authorization_options(socket))

  def load_job_logs_for_socket_result(socket), do: AdminReadSupport.job_logs(socket)

  def load_notices(options) when is_list(options) and options != [],
    do: load_authorized(&Notice.list_notices/2, options)

  def load_notices(_options), do: []

  def load_notices_for_socket(socket), do: load_notices(authorization_options(socket))

  @doc "读取公告列表并保留失败结果，供 LiveView 刷新反馈使用。"
  def load_notices_for_socket_result(socket, params \\ %{}),
    do: AdminReadSupport.notices(socket, params)

  def page_rows(rows, page_num, page_size), do: Pagination.page_rows(rows, page_num, page_size)

  def load_dict_data("", _options), do: []

  def load_dict_data(dict_type, options) when is_list(options) and options != [],
    do: load_authorized(&Dictionary.list_dict_data/2, options, %{"dictType" => dict_type})

  def load_dict_data(_dict_type, _options), do: []

  def load_dict_data_for_socket(socket, dict_type) do
    if dict_type_allowed?(socket, dict_type),
      do: load_dict_data(dict_type, authorization_options(socket)),
      else: []
  end

  @doc "读取字典条目并保留失败结果，供 LiveView 选择类型反馈使用。"
  def load_dict_data_for_socket_result(socket, dict_type),
    do: AdminReadSupport.dictionary_data(socket, dict_type, authorization_options(socket))

  def dict_type_allowed?(socket, dict_type) when is_binary(dict_type) do
    panel_allowed?(socket, "dicts") and
      Enum.any?(socket.assigns[:dict_type_rows] || [], &(&1["dictType"] == dict_type))
  end

  def dict_type_allowed?(_socket, _dict_type), do: false

  def load_dictionary_for_socket(socket, selected),
    do: load_dictionary(selected, authorization_options(socket), %{})

  def load_dictionary_for_socket(socket, selected, params),
    do: load_dictionary(selected, authorization_options(socket), params)

  @doc "读取字典类型和条目并保留失败结果，供 LiveView 刷新反馈使用。"
  def load_dictionary_for_socket_result(socket, selected, params \\ %{}),
    do: AdminReadSupport.dictionary(socket, selected, params)

  def load_dictionary(_selected, []), do: empty_dictionary()

  def load_dictionary(selected, options) when is_list(options) and options != [],
    do: load_dictionary(selected, options, %{})

  def load_dictionary(_selected, [], _params), do: empty_dictionary()

  def load_dictionary(selected, options, params)
      when is_list(options) and options != [] and is_map(params) do
    types = load_authorized(&Dictionary.list_dict_types/2, options, params)

    selected =
      if selected != "" and Enum.any?(types, &(&1["dictType"] == selected)),
        do: selected,
        else: List.first(types, %{})["dictType"] || ""

    data = load_dict_data(selected, options)
    %{types: types, selected: selected, data: data}
  end

  @doc "分别保留登录日志和操作审计的读取结果，供独立刷新使用。"
  def load_logs_for_socket_result(socket, filters \\ %{}) when is_map(filters),
    do: AdminReadSupport.logs(socket, filters)

  defp empty_dictionary, do: %{types: [], selected: "", data: []}

  defp load_user_rows(user, params) do
    case Excel.all_rows_result(&User.list_users(&1, user), params) do
      {:ok, rows} -> rows
      {:error, _reason} -> []
    end
  end

  defp load_authorized(fetcher, options, params \\ %{}) do
    if valid_authorization_options?(options) do
      case Excel.all_rows_result(fn page -> fetcher.(page, options) end, params) do
        {:ok, rows} -> rows
        {:error, _reason} -> []
      end
    else
      []
    end
  end

  defp valid_authorization_options?(options) do
    case Command.principal(options) do
      {:ok, principal} -> Identity.canonical?(Principal.scope_subject_id(principal))
      _ -> false
    end
  end

  def empty_notice_form, do: Forms.empty_notice_form()
  def empty_dept_form, do: Forms.empty_dept_form()
  def empty_post_form, do: Forms.empty_post_form()
  def empty_role_form, do: Forms.empty_role_form()
  def empty_menu_form, do: Forms.empty_menu_form()
  def empty_user_form, do: Forms.empty_user_form()
  def empty_config_form, do: Forms.empty_config_form()
  def empty_dict_type_form, do: Forms.empty_dict_type_form()
  def empty_dict_data_form, do: Forms.empty_dict_data_form()
  def empty_dict_data_form(dict_type), do: Forms.empty_dict_data_form(dict_type)
  def empty_job_form, do: Forms.empty_job_form()
  def empty_api_key_form, do: %{name: "", scopes: "", expires_at: ""}
  def empty_profile_form, do: Forms.empty_profile_form()
  def empty_password_form, do: Forms.empty_password_form()

  def notice_form_error(changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(fn {message, _opts} -> message end)
    |> inspect()
  end

  def load_depts_for_user(user) when is_map(user) do
    if Identity.canonical?(Principal.scope_subject_id(user)) and
         Authz.allowed?(user, "department:read"),
       do: OrganizationData.load_depts(user),
       else: []
  end

  def load_depts_for_user(_user), do: []

  def load_depts_for_socket(socket) do
    case AdminReadSupport.departments(socket) do
      {:ok, rows} -> rows
      {:error, _reason} -> []
    end
  end

  def load_roles(options) when is_list(options), do: OrganizationData.load_roles(options)

  def load_roles_for_socket(socket), do: load_roles(authorization_options(socket))

  def data_scope_label(scope), do: OrganizationData.data_scope_label(scope)

  def load_menus(options) when is_list(options), do: OrganizationData.load_menus(options)
  def load_menus_for_socket(socket), do: load_menus(authorization_options(socket))

  def menu_depth(parent_id, menus, seen), do: OrganizationData.menu_depth(parent_id, menus, seen)

  def menu_type_label(type, is_button),
    do: OrganizationData.menu_type_label(type, is_button)

  def dept_depth(ancestors), do: OrganizationData.dept_depth(ancestors)

  def assign_monitor(socket, feedback \\ nil, requested_page \\ nil) do
    MonitorSupport.assign_monitor(socket, feedback, requested_page)
  end

  def assign_monitor_resource(socket, resource),
    do: MonitorSupport.assign_monitor_resource(socket, resource)

  def monitor_access?(socket), do: MonitorSupport.access?(socket)

  def assign_profile(socket, refresh? \\ false) do
    case User.self_profile(authorization_options(socket)) do
      {:ok, profile} ->
        profile_user = profile["user"] || profile
        dirty? = socket.assigns[:profile_dirty] == true

        socket =
          assign(socket,
            active_panel: "profile",
            profile_baseline_form: profile_user,
            profile_loaded: true,
            password_form: empty_password_form(),
            profile_feedback: profile_refresh_feedback(dirty?, refresh?)
          )

        if dirty? do
          socket
        else
          assign(socket, profile_form: profile_user, profile_dirty: false)
        end

      {:error, reason} ->
        socket
        |> assign(active_panel: "profile")
        |> profile_read_failure(reason, "个人资料暂不可用，请重试")
    end
  rescue
    # 数据库读取异常时保留已有资料和加载状态，页面仍可重试。
    _error ->
      assign(socket, active_panel: "profile", profile_feedback: @profile_unavailable_feedback)
  end

  @doc "个人资料授权失败清空旧表单；其他读取故障保留已加载资料。"
  def profile_read_failure(socket, reason, message) do
    if ReadFailure.authorization_failure?(reason) do
      ReadFailure.handle(socket, :profile_form, :profile_feedback, reason, message)
    else
      assign(socket, profile_feedback: @profile_unavailable_feedback)
    end
  end

  defp profile_refresh_feedback(true, _refresh?),
    do: "资料已重新读取；未保存的修改仍保留。"

  defp profile_refresh_feedback(false, true), do: "个人资料已刷新。"
  defp profile_refresh_feedback(false, false), do: nil

  def normalize_options_param(params) do
    options =
      params["configOptions"]
      |> to_string()
      |> String.split(",", trim: true)
      |> Enum.map(&String.trim/1)

    Map.put(params, "configOptions", Jason.encode!(options))
  end

  # 将服务端失败转换为带级别的反馈，页面据此选择警示语义和视觉样式。
  def form_error({:error, %Ecto.Changeset{} = changeset}) do
    code = if notice_type_invalid?(changeset), do: :notice_type_invalid, else: :validation_failed
    Feedback.error(code, notice_form_error(changeset))
  end

  def form_error({:error, reason}), do: Feedback.from_reason(reason)
  def form_error(:error), do: Feedback.error(:internal_error, "操作失败")
  def form_error(_other), do: Feedback.error(:internal_error, "操作失败")

  def read_error_feedback(reason, message),
    do: AdminReadSupport.read_error_feedback(reason, message)

  def human_error(reason), do: Feedback.human_error(reason)

  # 保留公告类型长度校验的专用业务码，避免 LiveView 丢失 changeset 元数据。
  defp notice_type_invalid?(changeset) do
    {_message, options} = Keyword.get(changeset.errors, :notice_type, {nil, []})
    is_list(options) and Keyword.get(options, :validation) == :notice_type_invalid
  end

  def admin_socket?(socket) do
    case socket.assigns[:current_user] do
      user when is_map(user) ->
        # 事件入口已核对当前会话的权限列表，此处只判断其中是否包含管理员权限。
        Principal.admin?(Map.put(user, :permissions, List.wrap(socket.assigns[:permissions])))

      _ ->
        false
    end
  end

  def authenticated_socket?(socket), do: is_map(socket.assigns.current_user)

  defp current_user_id(socket),
    do: socket.assigns.current_user["userId"] || socket.assigns.current_user[:user_id]

  @doc "Returns the current LiveView principal as service-layer authorization options."
  def authorization_options(socket, permission \\ nil) do
    principal =
      (socket.assigns[:current_user] || %{})
      |> Map.put(:permissions, List.wrap(socket.assigns[:permissions]))

    if Identity.canonical?(Principal.scope_subject_id(principal)) do
      authorization = %{principal: principal}

      authorization =
        if is_binary(permission),
          do: Map.put(authorization, :permission, permission),
          else: authorization

      [authorization: authorization]
    else
      []
    end
  end

  @doc "Checks a permission retained by the authenticated LiveView session."
  def permission_socket?(socket, permission) when is_binary(permission) do
    case socket.assigns[:current_user] do
      user when is_map(user) ->
        principal = Map.put(user, :permissions, List.wrap(socket.assigns[:permissions]))

        Identity.canonical?(Principal.scope_subject_id(principal)) and
          Authz.allowed?(principal, permission)

      _ ->
        false
    end
  end

  def permission_socket?(_socket, _permission), do: false

  def panel_allowed?(socket, panel) do
    authenticated_socket?(socket) and
      (panel in ["overview", "profile"] or
         (Enum.any?(Map.get(@panel_permissions, panel, []), &permission_socket?(socket, &1)) and
            scope_panel_allowed?(
              socket.assigns.current_user,
              panel,
              socket.assigns[:permissions]
            )))
  end

  defp scope_panel_allowed?(nil, _panel, _permissions), do: false

  defp scope_panel_allowed?(user, panel, permissions) when is_map(user) do
    principal = Map.put(user, :permissions, List.wrap(permissions))

    case Map.get(@panel_resources, panel) do
      nil ->
        true

      resource ->
        Authz.resource_scope_allowed?(principal, resource, panel_scope_context(resource))
    end
  end

  defp scope_panel_allowed?(_user, _panel, _permissions), do: false

  defp panel_scope_context(resource) when resource in [:job, :notice], do: %{defer_owner: true}

  defp panel_scope_context(_resource), do: %{}

  defdelegate expire_authentication(socket, message),
    to: KeystonePhoenixWeb.Live.AdminAuthentication
end
