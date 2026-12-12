import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/keystone_phoenix start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :keystone_phoenix, KeystonePhoenixWeb.Endpoint, server: true
end

parse_integer_env = fn name, default, min, max ->
  raw = System.get_env(name, Integer.to_string(default))

  case Integer.parse(raw) do
    {value, ""} when value >= min and value <= max ->
      value

    _ ->
      raise "environment variable #{name} must be an integer in #{min}..#{max}"
  end
end

parse_boolean_env = fn name, default ->
  raw = System.get_env(name, to_string(default))

  case raw do
    value when value in ["true", "1"] -> true
    value when value in ["false", "0"] -> false
    _ -> raise "environment variable #{name} must be true or false"
  end
end

if config_env() != :test do
  config :keystone_phoenix, :password_policy, %{
    min_length: parse_integer_env.("PASSWORD_MIN_LENGTH", 12, 8, 256),
    require_uppercase: parse_boolean_env.("PASSWORD_REQUIRE_UPPERCASE", true),
    require_lowercase: parse_boolean_env.("PASSWORD_REQUIRE_LOWERCASE", true),
    require_digit: parse_boolean_env.("PASSWORD_REQUIRE_DIGIT", true),
    require_special: parse_boolean_env.("PASSWORD_REQUIRE_SPECIAL", true),
    disallowed:
      System.get_env(
        "PASSWORD_DISALLOWED",
        "password,password1,1234567890,qwerty123,admin"
      )
  }
end

config :keystone_phoenix, KeystonePhoenixWeb.Endpoint,
  http: [port: parse_integer_env.("PORT", 4000, 1, 65_535)]

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  allow_insecure_database =
    System.get_env("DATABASE_SSL_ALLOW_INSECURE", "false") in ["true", "1"]

  database_ssl =
    case System.get_env("DATABASE_SSL") do
      nil ->
        true

      value when value in ["true", "1"] ->
        true

      value when value in ["false", "0"] and allow_insecure_database ->
        false

      value when value in ["false", "0"] ->
        raise "DATABASE_SSL=false requires DATABASE_SSL_ALLOW_INSECURE=true"

      value ->
        raise "DATABASE_SSL must be true or false, got #{inspect(value)}"
    end

  database_ssl_opts =
    if database_ssl do
      hostname_check = [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]

      case System.get_env("DATABASE_SSL_CA") do
        ca_file when is_binary(ca_file) and ca_file != "" ->
          [verify: :verify_peer, cacertfile: ca_file, customize_hostname_check: hostname_check]

        _ ->
          [
            verify: :verify_peer,
            cacerts: :public_key.cacerts_get(),
            customize_hostname_check: hostname_check
          ]
      end
    else
      []
    end

  config :keystone_phoenix, KeystonePhoenix.Repo,
    ssl: database_ssl,
    ssl_opts: database_ssl_opts,
    url: database_url,
    pool_size: parse_integer_env.("POOL_SIZE", 10, 1, 1_000),
    pool_count: parse_integer_env.("POOL_COUNT", 1, 1, 100),
    idle_interval: parse_integer_env.("POOL_IDLE_INTERVAL_MS", 600_000, 1_000, 86_400_000),
    socket_options: maybe_ipv6

  config :keystone_phoenix,
    captcha_type: System.get_env("CAPTCHA_TYPE", "math"),
    job_scheduler_enabled: System.get_env("JOB_SCHEDULER_ENABLED", "true") in ["true", "1"],
    job_scheduler_interval_ms:
      parse_integer_env.("JOB_SCHEDULER_INTERVAL_MS", 1_000, 250, 86_400_000),
    job_scheduler_empty_interval_ms:
      parse_integer_env.("JOB_SCHEDULER_EMPTY_INTERVAL_MS", 600_000, 250, 600_000),
    job_task_max_children: parse_integer_env.("JOB_TASK_MAX_CHILDREN", 64, 1, 10_000),
    job_execution_timeout_ms:
      parse_integer_env.("JOB_EXECUTION_TIMEOUT_MS", 30_000, 250, 86_400_000),
    auth_session_cleanup_interval_ms:
      parse_integer_env.("AUTH_SESSION_CLEANUP_INTERVAL_MS", 600_000, 250, 86_400_000),
    mfa_challenge_cleanup_interval_ms:
      parse_integer_env.("MFA_CHALLENGE_CLEANUP_INTERVAL_MS", 600_000, 1_000, 86_400_000),
    mfa_challenge_cleanup_batch_size:
      parse_integer_env.("MFA_CHALLENGE_CLEANUP_BATCH_SIZE", 500, 1, 10_000),
    passkey_cleanup_interval_ms:
      parse_integer_env.("PASSKEY_CLEANUP_INTERVAL_MS", 600_000, 1_000, 86_400_000),
    jwt_key_registry_cleanup_interval_ms:
      parse_integer_env.("JWT_KEY_REGISTRY_CLEANUP_INTERVAL_MS", 3_600_000, 1_000, 86_400_000),
    monitor_snapshot_interval_ms:
      parse_integer_env.("MONITOR_SNAPSHOT_INTERVAL_MS", 1_000, 250, 86_400_000),
    telemetry_period_ms: parse_integer_env.("TELEMETRY_PERIOD_MS", 10_000, 250, 86_400_000),
    telemetry_auth_session_period_ms:
      parse_integer_env.("TELEMETRY_AUTH_SESSION_PERIOD_MS", 600_000, 1_000, 86_400_000),
    telemetry_console_reporter:
      System.get_env("TELEMETRY_CONSOLE_REPORTER", "false") in ["true", "1"],
    repo_pool_queue_alert_threshold:
      parse_integer_env.("REPO_POOL_QUEUE_ALERT_THRESHOLD", 1, 1, 1_000_000)

  config :keystone_phoenix,
    file_base_dir: System.get_env("FILE_BASE_DIR", "/var/lib/keystone/resources")

  jwt_private_key =
    System.get_env("JWT_PRIVATE_KEY") ||
      raise """
      environment variable JWT_PRIVATE_KEY is missing.
      Provide a PEM encoded RSA private key for RS256 token signing.
      """

  jwt_public_key = System.get_env("JWT_PUBLIC_KEY")
  jwt_audience = System.get_env("JWT_AUDIENCE", "keystone-api")
  jwt_key_id = System.get_env("JWT_KEY_ID", "keystone")

  mfa_master_key =
    System.get_env("MFA_MASTER_KEY") ||
      raise "environment variable MFA_MASTER_KEY is missing"

  mfa_recovery_pepper =
    System.get_env("MFA_RECOVERY_PEPPER") ||
      raise "environment variable MFA_RECOVERY_PEPPER is missing"

  if byte_size(mfa_recovery_pepper) < 16 do
    raise "environment variable MFA_RECOVERY_PEPPER must contain at least 16 bytes"
  end

  mfa_master_key_version = parse_integer_env.("MFA_MASTER_KEY_VERSION", 1, 1, 1_000_000)

  mfa_challenge_lifetime_seconds =
    parse_integer_env.("MFA_CHALLENGE_LIFETIME_SECONDS", 300, 60, 600)

  mfa_step_up_issue_max_requests =
    parse_integer_env.("MFA_STEP_UP_ISSUE_MAX_REQUESTS", 10, 1, 10_000)

  mfa_step_up_issue_window_seconds =
    parse_integer_env.("MFA_STEP_UP_ISSUE_WINDOW_SECONDS", 60, 1, 86_400)

  config :keystone_phoenix,
    jwt_private_key: jwt_private_key,
    jwt_public_key: jwt_public_key,
    jwt_audience: jwt_audience,
    jwt_key_id: jwt_key_id,
    mfa_master_key: mfa_master_key,
    mfa_master_key_version: mfa_master_key_version,
    mfa_recovery_pepper: mfa_recovery_pepper,
    mfa_challenge_lifetime_seconds: mfa_challenge_lifetime_seconds,
    mfa_step_up_issue_max_requests: mfa_step_up_issue_max_requests,
    mfa_step_up_issue_window_seconds: mfa_step_up_issue_window_seconds

  oidc_enabled = parse_boolean_env.("OIDC_ENABLED", false)
  oidc_client_secret = System.get_env("OIDC_CLIENT_SECRET")

  oidc_required_env = %{
    "OIDC_ISSUER" => System.get_env("OIDC_ISSUER"),
    "OIDC_AUTHORIZATION_ENDPOINT" => System.get_env("OIDC_AUTHORIZATION_ENDPOINT"),
    "OIDC_TOKEN_ENDPOINT" => System.get_env("OIDC_TOKEN_ENDPOINT"),
    "OIDC_JWKS_URI" => System.get_env("OIDC_JWKS_URI"),
    "OIDC_CLIENT_ID" => System.get_env("OIDC_CLIENT_ID"),
    "OIDC_REDIRECT_URI" => System.get_env("OIDC_REDIRECT_URI")
  }

  oidc_missing_env =
    oidc_required_env
    |> Enum.filter(fn {_name, value} -> is_nil(value) or String.trim(value) == "" end)
    |> Enum.map(&elem(&1, 0))

  if oidc_enabled and is_nil(oidc_client_secret) do
    raise "environment variable OIDC_CLIENT_SECRET is missing when OIDC_ENABLED=true"
  end

  if oidc_enabled and oidc_missing_env != [] do
    raise "environment variables #{Enum.join(oidc_missing_env, ", ")} are missing when OIDC_ENABLED=true"
  end

  config :keystone_phoenix, :oidc,
    enabled: oidc_enabled,
    issuer: System.get_env("OIDC_ISSUER"),
    authorization_endpoint: System.get_env("OIDC_AUTHORIZATION_ENDPOINT"),
    token_endpoint: System.get_env("OIDC_TOKEN_ENDPOINT"),
    jwks_uri: System.get_env("OIDC_JWKS_URI"),
    client_id: System.get_env("OIDC_CLIENT_ID"),
    client_secret: oidc_client_secret,
    redirect_uri: System.get_env("OIDC_REDIRECT_URI"),
    audience: System.get_env("OIDC_AUDIENCE", jwt_audience),
    scopes: String.split(System.get_env("OIDC_SCOPES", "openid profile email")),
    code_ttl_seconds: parse_integer_env.("OIDC_CODE_TTL_SECONDS", 300, 60, 600),
    auto_provision: parse_boolean_env.("OIDC_AUTO_PROVISION", false),
    http_client: KeystonePhoenix.Auth.Oidc.HttpClient

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host =
    System.get_env("PHX_HOST") ||
      raise "environment variable PHX_HOST is missing"

  allowed_hosts =
    System.get_env("PHX_ALLOWED_HOSTS", host)
    |> String.split(",", trim: true)
    |> Enum.map(&String.downcase(String.trim(&1)))
    |> Enum.uniq()

  if allowed_hosts == [] do
    raise "PHX_ALLOWED_HOSTS must contain at least one host in production"
  end

  force_ssl = parse_boolean_env.("PHX_FORCE_SSL", true)
  allow_insecure_http = parse_boolean_env.("PHX_ALLOW_INSECURE_HTTP", false)

  passkey_scheme = if force_ssl, do: "https", else: "http"
  passkey_origin = System.get_env("PASSKEY_ORIGIN", "#{passkey_scheme}://#{host}")
  passkey_rp_id = System.get_env("PASSKEY_RP_ID", host)

  config :keystone_phoenix,
    passkey: [
      enabled: parse_boolean_env.("PASSKEY_ENABLED", false),
      rp_id: passkey_rp_id,
      origin: passkey_origin,
      rp_name: System.get_env("PASSKEY_RP_NAME", "Keystone Phoenix"),
      user_verification: System.get_env("PASSKEY_USER_VERIFICATION", "required"),
      challenge_ttl_seconds: parse_integer_env.("PASSKEY_CHALLENGE_TTL_SECONDS", 120, 30, 300)
    ]

  if not force_ssl and not allow_insecure_http do
    raise "PHX_FORCE_SSL=false requires PHX_ALLOW_INSECURE_HTTP=true"
  end

  cors_allowed_origins =
    System.get_env("CORS_ALLOWED_ORIGINS", "")
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.uniq()
    |> Enum.map(fn origin ->
      uri = URI.parse(origin)

      local_http? = uri.scheme == "http" and uri.host in ["localhost", "127.0.0.1", "::1"]

      valid? =
        uri.scheme == "https" or local_http?

      valid? =
        valid? and is_binary(uri.host) and uri.host != "" and
          uri.path in [nil, ""] and is_nil(uri.query) and is_nil(uri.fragment) and
          is_nil(uri.userinfo)

      if valid? do
        origin
      else
        raise "CORS_ALLOWED_ORIGINS contains an invalid or insecure origin: #{inspect(origin)}"
      end
    end)

  validate_proxy_cidr = fn network, prefix, cidr ->
    case :inet.parse_address(String.to_charlist(network)) do
      {:ok, address} ->
        bits = if tuple_size(address) == 4, do: 32, else: 128

        parsed_prefix =
          case prefix do
            nil ->
              bits

            value ->
              case Integer.parse(value) do
                {number, ""} -> number
                _ -> -1
              end
          end

        if parsed_prefix in 0..bits do
          cidr
        else
          raise "TRUSTED_PROXY_CIDRS contains an invalid prefix: #{inspect(cidr)}"
        end

      {:error, _reason} ->
        raise "TRUSTED_PROXY_CIDRS contains an invalid address: #{inspect(cidr)}"
    end
  end

  trusted_proxy_cidrs =
    System.get_env("TRUSTED_PROXY_CIDRS", "")
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.uniq()
    |> Enum.map(fn cidr ->
      case String.split(cidr, "/", parts: 2) do
        [network] -> validate_proxy_cidr.(network, nil, cidr)
        [network, prefix] -> validate_proxy_cidr.(network, prefix, cidr)
        _ -> raise "TRUSTED_PROXY_CIDRS contains an invalid CIDR: #{inspect(cidr)}"
      end
    end)

  config :keystone_phoenix, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :keystone_phoenix,
    cors_allowed_origins: cors_allowed_origins,
    trusted_proxy_cidrs: trusted_proxy_cidrs,
    allowed_hosts: allowed_hosts,
    force_ssl_enabled: force_ssl

  config :keystone_phoenix, KeystonePhoenixWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://bandit.hexdocs.pm/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :keystone_phoenix, KeystonePhoenixWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://plug.hexdocs.pm/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :keystone_phoenix, KeystonePhoenixWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.
end
