defmodule KeystonePhoenix.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    ensure_file_base_dir!()

    children =
      [
        KeystonePhoenixWeb.Telemetry,
        KeystonePhoenix.RuntimeStore,
        KeystonePhoenix.Monitor.CpuSampler,
        KeystonePhoenix.Repo,
        # 操作审计最多并发一个后台写入，给业务请求保留数据库连接。
        {Task.Supervisor, name: KeystonePhoenix.OperationAuditWriter, max_children: 1},
        KeystonePhoenix.Auth.SessionCleanup,
        KeystonePhoenix.Auth.Mfa.ChallengeCleanup,
        KeystonePhoenix.Auth.JwtKeyCleanup,
        KeystonePhoenix.Auth.Passkey.Cleanup,
        KeystonePhoenix.Job.Lock,
        {Task.Supervisor,
         name: KeystonePhoenix.JobTaskSupervisor,
         max_children: Application.get_env(:keystone_phoenix, :job_task_max_children, 64)},
        {DNSCluster,
         query: Application.get_env(:keystone_phoenix, :dns_cluster_query) || :ignore},
        {Phoenix.PubSub, name: KeystonePhoenix.PubSub},
        scheduler_child(),
        # Start a worker by calling: KeystonePhoenix.Worker.start_link(arg)
        # {KeystonePhoenix.Worker, arg},
        # Start to serve requests, typically the last entry
        KeystonePhoenixWeb.Endpoint
      ]
      |> List.flatten()

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: KeystonePhoenix.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp scheduler_child do
    if Application.get_env(:keystone_phoenix, :job_scheduler_enabled, true) do
      KeystonePhoenix.Job.Scheduler
    else
      []
    end
  end

  defp ensure_file_base_dir! do
    directory =
      Application.get_env(:keystone_phoenix, :file_base_dir, "uploads")
      |> Path.expand()

    probe = Path.join(directory, ".keystone-startup-write-probe-#{System.unique_integer()}")

    result =
      with :ok <- File.mkdir_p(directory),
           :ok <- File.write(probe, "ok", [:exclusive]),
           :ok <- File.rm(probe) do
        :ok
      end

    case result do
      :ok ->
        :ok

      {:error, reason} ->
        _ = File.rm(probe)
        raise "FILE_BASE_DIR=#{directory} is not writable (#{inspect(reason)})"
    end
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    KeystonePhoenixWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
