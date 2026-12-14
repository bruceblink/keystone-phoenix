defmodule KeystonePhoenixWeb.Router do
  use KeystonePhoenixWeb, :router

  import Phoenix.LiveView.Router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :preserve_forgelab_opener
  end

  pipeline :docs do
    plug :accepts, ["html", "json"]
    plug :fetch_session
    plug :put_secure_browser_headers
  end

  pipeline :liveview_session do
    plug :accepts, ["json"]
    plug :fetch_session
    plug :protect_from_forgery
  end

  pipeline :forgelab_bridge do
    plug :accepts, ["html"]
    plug :fetch_session
  end

  pipeline :forgelab_logout do
    plug :accepts, ["json"]
    plug :fetch_session
  end

  pipeline :api do
    # JSON 请求和 XLSX 下载共用认证管线。审计由控制器入口登记一次。
    plug :accepts, ["json", "xlsx"]
    plug :capabilities_no_store

    # 业务接口支持 Bearer 和 API Key；敏感的人类会话入口由 RejectApiKey 拒绝。
    plug KeystonePhoenixWeb.Plugs.ApiKeyAuthenticate
  end

  pipeline :event_stream do
    plug :accepts, ["sse"]
  end

  pipeline :oidc_browser do
    plug :accepts, ["html", "json"]
    plug :fetch_session
    plug KeystonePhoenixWeb.Plugs.ApiKeyAuthenticate
    plug KeystonePhoenixWeb.Plugs.RejectApiKey
  end

  pipeline :passkey_public do
    plug :accepts, ["json"]
    plug :fetch_session
    plug KeystonePhoenixWeb.Plugs.RejectApiKey
  end

  pipeline :passkey_registration do
    plug KeystonePhoenixWeb.Plugs.Authenticate
    plug KeystonePhoenixWeb.Plugs.RequireMfaStepUp
  end

  pipeline :protected_profile_resources do
    plug KeystonePhoenixWeb.Plugs.Authenticate
  end

  # 所有 HTTP API 使用与 Keystone Native 相同的 /api/v1 外部前缀。
  scope "/", KeystonePhoenixWeb do
    pipe_through :browser

    # Phoenix LiveView 与 admin-web 使用相同的深链接路径；页面仍由一个认证 LiveView 承载。
    live "/", LoginLive, :index
    live "/login", LoginLive, :login
    live "/monitor", LoginLive, :monitor
    live "/dashboard", LoginLive, :dashboard
    live "/users", LoginLive, :users
    live "/roles", LoginLive, :roles
    live "/departments", LoginLive, :departments
    live "/posts", LoginLive, :posts
    live "/menus", LoginLive, :menus
    live "/api-keys", LoginLive, :api_keys
    live "/audit/operations", LoginLive, :operations_audit
    live "/audit/login", LoginLive, :login_audit
    live "/jobs", LoginLive, :jobs
    live "/configs", LoginLive, :configs
    live "/dictionaries", LoginLive, :dictionaries
    live "/notices", LoginLive, :notices
    live "/profile", LoginLive, :profile
    get "/profile/avatar/*path", ResourceController, :avatar
  end

  scope "/", KeystonePhoenixWeb do
    pipe_through :docs

    get "/swagger", ApiDocsController, :swagger
    get "/openapi", ApiDocsController, :openapi
  end

  scope "/api", KeystonePhoenixWeb do
    pipe_through :docs

    get "/swagger", ApiDocsController, :swagger
    get "/openapi", ApiDocsController, :openapi
  end

  scope "/auth", KeystonePhoenixWeb do
    pipe_through :liveview_session

    post "/liveview-session", LiveViewSessionController, :store
    delete "/liveview-session", LiveViewSessionController, :clear
  end

  scope "/forgelab", KeystonePhoenixWeb do
    pipe_through :forgelab_bridge

    get "/session", ForgeLabSessionController, :show
  end

  scope "/forgelab", KeystonePhoenixWeb do
    pipe_through :forgelab_logout

    post "/session/logout", ForgeLabSessionController, :logout
  end

  scope "/", KeystonePhoenixWeb do
    pipe_through [:browser, :protected_profile_resources]

    get "/profile/*path", ResourceController, :show
  end

  scope "/api/v1", KeystonePhoenixWeb do
    pipe_through :oidc_browser

    get "/auth/oidc/authorize", OidcController, :authorize
    get "/auth/oidc/callback", OidcController, :callback
  end

  scope "/api/v1/auth/webauthn", KeystonePhoenixWeb do
    pipe_through :passkey_public

    get "/login/options", PasskeyController, :authentication_challenge
    post "/login", PasskeyController, :authentication
  end

  scope "/api/v1/auth/webauthn", KeystonePhoenixWeb do
    pipe_through [:passkey_public, :passkey_registration]

    get "/register/options", PasskeyController, :registration_challenge
    post "/register", PasskeyController, :registration
  end

  scope "/api/v1", KeystonePhoenixWeb do
    pipe_through :api

    get "/health", HealthController, :show
    get "/health/ready", HealthController, :ready
    get "/health/local", HealthController, :local
    get "/file/download", FileController, :download
    post "/file/upload", FileController, :upload
    post "/file/uploads", FileController, :uploads
    get "/monitor/cacheInfo", MonitorController, :cache_info
    get "/monitor/serverInfo", MonitorController, :server_info
    get "/monitor/onlineUsers", MonitorController, :online_users
    get "/monitor/security", MonitorController, :security_metrics
    get "/monitor/security/report", MonitorController, :security_report
    delete "/monitor/onlineUser/:session_id", MonitorController, :logout_online_user
    get "/jobs", JobController, :list
    get "/jobs/invoke-targets", JobController, :invoke_targets
    get "/jobs/logs", JobController, :logs
    get "/jobs/:job_id", JobController, :show
    post "/jobs", JobController, :create
    put "/jobs/:job_id", JobController, :update
    put "/jobs/:job_id/status", JobController, :change_status
    post "/jobs/:job_id/trigger", JobController, :run
    delete "/jobs/:job_id", JobController, :delete_single
    delete "/jobs", JobController, :delete
    get "/auth/rsa-public-key", AuthController, :public_key
    get "/auth/me/capabilities", AuthCapabilitiesController, :show
    get "/forgelab/access", ForgeLabController, :access
    post "/auth/login", AuthController, :login
    post "/auth/refresh", AuthController, :refresh
    post "/auth/logout", AuthController, :logout
    post "/auth/change-initial-password", AuthController, :change_initial_password
    post "/auth/mfa/verify", AuthController, :verify_mfa
    post "/auth/mfa/enroll", AuthController, :begin_mfa_enrollment
    post "/auth/mfa/enroll/verify", AuthController, :verify_mfa_enrollment
    post "/auth/mfa/recovery-codes/rotate", AuthController, :rotate_mfa_recovery_codes
    put "/auth/mfa/policy/:user_id", AuthController, :set_mfa_policy
    post "/auth/mfa/step-up", AuthController, :begin_mfa_step_up
    post "/auth/mfa/step-up/verify", AuthController, :verify_mfa_step_up
    post "/api-keys", ApiKeyController, :create
    get "/api-keys", ApiKeyController, :index
    post "/api-keys/:id/rotate", ApiKeyController, :rotate
    delete "/api-keys/:id", ApiKeyController, :delete
    get "/permissions/catalog", PermissionCatalogController, :index
    get "/dictionaries", DictionaryController, :list_types
    get "/dictionaries/:dict_type/items", DictionaryController, :list_data_by_type
    post "/dictionaries", DictionaryController, :create_type
    put "/dictionaries/types/:code", DictionaryController, :update_type
    delete "/dictionaries/types/:code", DictionaryController, :delete_type
    post "/dictionaries/:dict_type/items", DictionaryController, :create_data
    put "/dictionaries/items/:dict_code", DictionaryController, :update_data
    delete "/dictionaries/items/:dict_code", DictionaryController, :delete_data
    get "/configs", ConfigController, :list
    get "/configs/:config_id", ConfigController, :show
    post "/configs", ConfigController, :create
    put "/configs/:config_id", ConfigController, :update
    delete "/configs/:config_id", ConfigController, :delete
    get "/users", UserController, :list
    get "/users/export", UserController, :export
    post "/users/import", UserController, :import
    get "/users/:user_id", UserController, :show
    post "/users", UserController, :create
    put "/users/:user_id", UserController, :update
    delete "/users", UserController, :delete
    delete "/users/:user_id", UserController, :delete_single
    put "/users/:user_id/password", UserController, :reset_password
    put "/users/:user_id/status", UserController, :change_status
    get "/departments", DepartmentController, :list
    get "/departments/dropdown", DepartmentController, :dropdown
    post "/departments", DepartmentController, :create
    put "/departments/:dept_id", DepartmentController, :update
    delete "/departments/:dept_id", DepartmentController, :delete
    get "/posts", PostController, :list
    get "/posts/export", PostController, :export
    post "/posts", PostController, :create
    put "/posts/:post_id", PostController, :update
    delete "/posts/:post_id", PostController, :delete
    get "/roles", RoleController, :list
    get "/roles/export", RoleController, :export
    post "/roles", RoleController, :create
    put "/roles/:role_id", RoleController, :update
    delete "/roles", RoleController, :delete
    delete "/roles/:role_id", RoleController, :delete
    put "/roles/:role_id/permissions", RoleController, :permissions
    get "/roles/:role_id/users", RoleController, :users
    put "/roles/:role_id/users", RoleController, :assign_users
    delete "/roles/:role_id/users", RoleController, :revoke_users
    get "/menus", MenuController, :list
    get "/menus/dropdown", MenuController, :dropdown
    post "/menus", MenuController, :create
    put "/menus/:menu_id", MenuController, :update
    put "/menus/:menu_id/roles", MenuController, :assign_roles
    get "/menus/:menu_id/roles", MenuController, :roles
    delete "/menus/:menu_id", MenuController, :delete
    get "/notices", NoticeController, :public_list
    get "/notices/manage", NoticeController, :manage_list
    post "/notices", NoticeController, :create
    put "/notices/:notice_id", NoticeController, :update
    post "/notices/:notice_id/publish", NoticeController, :publish
    delete "/notices", NoticeController, :delete
    delete "/notices/:notice_id", NoticeController, :delete
    get "/notifications", NotificationController, :index
    get "/notifications/:id", NotificationController, :show
    post "/notifications/:id/read", NotificationController, :read
    get "/login-logs", LogController, :login_logs
    get "/login-logs/export", LogController, :export_login_logs
    get "/operation-logs", LogController, :operation_logs
    get "/operation-logs/export", LogController, :export_operation_logs
    get "/profile", ProfileController, :show
    put "/profile", ProfileController, :update
    put "/profile/password", ProfileController, :update_password
    put "/profile/avatar", ProfileController, :update_avatar
  end

  scope "/api", KeystonePhoenixWeb do
    pipe_through :api

    get "/.well-known/jwks.json", JwkController, :show
  end

  # 在 API Key 认证或人类会话认证可能提前结束请求前设置禁止缓存头。
  defp capabilities_no_store(conn, _opts) do
    if conn.request_path in ["/api/v1/auth/me/capabilities", "/api/v1/forgelab/access"] do
      Plug.Conn.put_resp_header(conn, "cache-control", "no-store")
    else
      conn
    end
  end

  defp preserve_forgelab_opener(conn, _opts) do
    params = URI.decode_query(conn.query_string || "")
    allowed_origins = Application.get_env(:keystone_phoenix, :cors_allowed_origins, [])

    if conn.request_path == "/login" and params["forgelab_origin"] in allowed_origins do
      Plug.Conn.put_resp_header(conn, "cross-origin-opener-policy", "unsafe-none")
    else
      conn
    end
  end
end
