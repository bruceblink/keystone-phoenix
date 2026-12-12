defmodule KeystonePhoenix.Job do
  @moduledoc "Query, command, and execution boundary for scheduled jobs."

  import Ecto.Query

  alias KeystonePhoenix.Audit
  alias KeystonePhoenix.Job.Authorization
  alias KeystonePhoenix.Job.{DefinitionPolling, Invoke, Runner, SysJob, SysJobLog}
  alias KeystonePhoenix.Pagination
  alias KeystonePhoenix.Params
  alias KeystonePhoenix.Repo

  @job_attrs [
    {"code", :job_code},
    {"jobCode", :job_code},
    {"jobName", :job_name},
    {"jobGroup", :job_group},
    {"invokeTarget", :invoke_target},
    {"jobParams", :job_params},
    {"cronExpression", :cron_expression},
    {"concurrent", :concurrent},
    {"status", :status},
    {"remark", :remark}
  ]

  @doc "Returns a paginated task list."
  def list_jobs(params \\ %{}) do
    query = from(job in SysJob, order_by: [desc: job.create_time, desc: job.job_id])
    query = filter_keyword(query, params["keyword"] || params[:keyword])
    query = filter_contains(query, :job_name, params["jobName"] || params[:job_name])
    query = filter_contains(query, :job_group, params["jobGroup"] || params[:job_group])
    query = filter_job_status(query, params["status"] || params[:status])
    paginate(query, params, :job_id, &job_to_map/1)
  end

  defp list_jobs_scoped(params, scope) do
    query = from(job in SysJob, order_by: [desc: job.create_time, desc: job.job_id])
    query = owner_filter(query, scope)
    query = filter_keyword(query, params["keyword"] || params[:keyword])
    query = filter_contains(query, :job_name, params["jobName"] || params[:job_name])
    query = filter_contains(query, :job_group, params["jobGroup"] || params[:job_group])
    query = filter_job_status(query, params["status"] || params[:status])
    paginate(query, params, :job_id, &job_to_map/1)
  end

  @doc "在检查任务权限和资源范围后查询任务列表。"
  def list_jobs(params, options) when is_map(params) and is_list(options) do
    with {:ok, scope} <- Authorization.authorize_read(options, "job:read") do
      {:ok, list_jobs_scoped(params, scope)}
    end
  end

  def list_jobs_all(params, options) when is_map(params) and is_list(options) do
    with {:ok, scope} <- Authorization.authorize_read(options, "job:read") do
      query = from(job in SysJob, order_by: [desc: job.create_time, desc: job.job_id])
      query = owner_filter(query, scope)
      query = filter_keyword(query, params["keyword"] || params[:keyword])
      query = filter_contains(query, :job_name, params["jobName"] || params[:job_name])
      query = filter_contains(query, :job_group, params["jobGroup"] || params[:job_group])
      query = filter_job_status(query, params["status"] || params[:status])
      {:ok, Repo.all(query) |> Enum.map(&job_to_map/1)}
    end
  end

  @doc "在检查任务权限和资源范围后查询任务分页。"
  def list_jobs_page_all(params, options) when is_map(params) and is_list(options) do
    with {:ok, scope} <- Authorization.authorize_read(options, "job:read") do
      query = from(job in SysJob, order_by: [desc: job.create_time, desc: job.job_id])
      query = owner_filter(query, scope)
      query = filter_keyword(query, params["keyword"] || params[:keyword])
      query = filter_contains(query, :job_name, params["jobName"] || params[:job_name])
      query = filter_contains(query, :job_group, params["jobGroup"] || params[:job_group])
      query = filter_job_status(query, params["status"] || params[:status])
      {:ok, paginate(query, params, :job_id, &job_to_map/1)}
    end
  end

  @doc "Returns one task definition."
  def get_job(id) do
    case Params.parse_uuid(id) do
      {:ok, id} ->
        case Repo.get(SysJob, id) do
          nil -> {:error, :not_found}
          job -> {:ok, job}
        end

      :error ->
        {:error, :not_found}
    end
  end

  defp get_job_scoped(id, scope) do
    case Params.parse_uuid(id) do
      {:ok, id} ->
        query = from(job in SysJob, where: job.job_id == ^id)

        case Repo.one(owner_filter(query, scope)) do
          nil -> {:error, :not_found}
          job -> {:ok, job}
        end

      :error ->
        {:error, :not_found}
    end
  end

  @doc "在检查任务权限和资源范围后查询单个任务。"
  def get_job(id, options) when is_list(options) do
    with {:ok, scope} <- Authorization.authorize_read(options, "job:read") do
      get_job_scoped(id, scope)
    end
  end

  @doc "Creates and validates a task definition."
  def create_job(attrs, options)

  def create_job(attrs, options) when is_map(attrs) and is_list(options) do
    with {:ok, _scope} <- Authorization.authorize(options, "job:create") do
      attrs
      |> do_create_job(KeystonePhoenix.Authz.Command.actor_id(options))
      |> DefinitionPolling.notify_enabled()
    end
  end

  def create_job(_attrs, _options), do: {:error, :authorization_required}

  defp do_create_job(attrs, actor_id) when is_map(attrs) do
    attrs = normalize_attrs(attrs)

    with :ok <- Invoke.validate_target(attrs[:invoke_target], attrs[:job_params]),
         changeset =
           SysJob.changeset(%SysJob{}, attrs)
           |> Audit.put_actor(:creator_id, actor_id)
           |> Ecto.Changeset.put_change(:created_by, actor_id),
         true <- changeset.valid? do
      Repo.insert(changeset)
    else
      false -> {:error, SysJob.changeset(%SysJob{}, attrs)}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Updates and validates a task definition."
  def update_job(id, attrs, options)

  def update_job(id, attrs, options) when is_map(attrs) and is_list(options) do
    with {:ok, scope} <- Authorization.authorize(options, "job:update") do
      id
      |> do_update_job(attrs, KeystonePhoenix.Authz.Command.actor_id(options), scope)
      |> DefinitionPolling.notify_enabled()
    end
  end

  def update_job(_id, _attrs, _options), do: {:error, :authorization_required}

  defp do_update_job(id, attrs, actor_id, scope) when is_map(attrs) do
    with {:ok, job} <- get_job_scoped(id, scope),
         attrs <- normalize_attrs(attrs),
         :ok <- Invoke.validate_target(attrs[:invoke_target], attrs[:job_params]),
         changeset = SysJob.changeset(job, attrs) |> Audit.put_actor(:updater_id, actor_id),
         true <- changeset.valid? do
      Repo.update(changeset)
    else
      false ->
        case get_job_scoped(id, scope) do
          {:ok, job} ->
            changeset = SysJob.changeset(job, normalize_attrs(attrs))
            {:error, Audit.put_actor(changeset, :updater_id, actor_id)}

          error ->
            error
        end

      {:error, reason} ->
        {:error, reason}

      error ->
        error
    end
  end

  @doc "Changes a task status and returns the updated definition."
  def update_job_status(id, status, options)

  def update_job_status(id, status, options) when is_list(options) do
    with {:ok, scope} <- Authorization.authorize(options, "job:update-status") do
      id
      |> do_update_job_status(status, KeystonePhoenix.Authz.Command.actor_id(options), scope)
      |> DefinitionPolling.notify_enabled()
    end
  end

  def update_job_status(_id, _status, _options), do: {:error, :authorization_required}

  defp do_update_job_status(id, status, actor_id, scope) do
    with {:ok, job} <- get_job_scoped(id, scope),
         {:ok, status} <- positive_status(status) do
      job
      |> Ecto.Changeset.change(status: status)
      |> Audit.put_actor(:updater_id, actor_id)
      |> Repo.update()
    end
  end

  @doc "Deletes task definitions while preserving their execution logs."
  def delete_jobs(ids, options)

  def delete_jobs(ids, options) when is_list(options) do
    with {:ok, scope} <- Authorization.authorize(options, "job:delete") do
      do_delete_jobs(ids, scope)
    end
  end

  def delete_jobs(_ids, _options), do: {:error, :authorization_required}

  defp do_delete_jobs(ids, scope) when is_list(ids) do
    ids = ids |> Enum.map(&parse_uuid/1) |> Enum.uniq()

    if ids == [] or Enum.any?(ids, &is_nil/1) do
      {:error, :invalid_ids}
    else
      query = from(job in SysJob, where: job.job_id in ^ids)

      Repo.transaction(fn ->
        scoped = owner_filter(query, scope)
        count = Repo.aggregate(scoped, :count, :job_id)

        if count != length(ids) do
          Repo.rollback(:not_found)
        else
          Repo.delete_all(scoped)
          :ok
        end
      end)
      |> case do
        {:ok, :ok} -> :ok
        {:error, reason} -> {:error, reason}
      end
    end
  end

  @doc "Runs a task immediately and persists a manual execution log."
  def run_job(id, options)

  def run_job(id, options) when is_list(options) do
    with {:ok, scope} <- Authorization.authorize(options, "job:run") do
      do_run_job(id, scope)
    end
  end

  def run_job(_id, _options), do: {:error, :authorization_required}

  defp do_run_job(id, scope) do
    with {:ok, job} <- get_job_scoped(id, scope),
         :ok <- Invoke.validate_target(job.invoke_target, job.job_params) do
      run_manual_job(job)
    end
  end

  defp run_manual_job(job) do
    timeout_ms = Application.get_env(:keystone_phoenix, :job_execution_timeout_ms, 30_000)

    supervisor =
      Application.get_env(
        :keystone_phoenix,
        :job_task_supervisor,
        KeystonePhoenix.JobTaskSupervisor
      )

    try do
      task =
        Task.Supervisor.async_nolink(supervisor, fn ->
          Runner.run(job, 2)
        end)

      case Task.yield(task, timeout_ms) do
        {:ok, result} ->
          result

        {:exit, _reason} ->
          {:error, :execute_failed}

        nil ->
          case Task.shutdown(task, :brutal_kill) do
            {:ok, result} ->
              result

            {:exit, _reason} ->
              _ = Runner.record_timeout(job, timeout_ms, 2)
              {:error, :execution_timeout}

            nil ->
              _ = Runner.record_timeout(job, timeout_ms, 2)
              {:error, :execution_timeout}
          end
      end
    rescue
      RuntimeError -> {:error, :resource_exhausted}
    catch
      :exit, _reason -> {:error, :resource_exhausted}
    end
  end

  @doc "Cancels automatic runs currently executing for a task."
  def cancel_job(id, options)

  def cancel_job(id, options) when is_list(options) do
    with {:ok, scope} <- Authorization.authorize(options, "job:run") do
      do_cancel_job(id, scope)
    end
  end

  def cancel_job(_id, _options), do: {:error, :authorization_required}

  defp do_cancel_job(id, scope) do
    case parse_uuid(id) do
      nil ->
        {:error, :invalid_id}

      job_id ->
        with {:ok, _job} <- get_job_scoped(job_id, scope) do
          if Process.whereis(KeystonePhoenix.Job.Scheduler) do
            KeystonePhoenix.Job.Scheduler.cancel(job_id)
          else
            :not_found
          end
        else
          {:error, :not_found} -> :not_found
        end
    end
  end

  @doc "Returns available allow-listed invocation targets."
  def invoke_targets, do: Invoke.targets()

  @doc "在检查任务权限和资源范围后读取允许的调用目标。"
  def invoke_targets(options) when is_list(options) do
    with {:ok, _scope} <- Authorization.authorize_read(options, "job:read") do
      {:ok, invoke_targets()}
    end
  end

  @doc "Returns paginated execution logs."
  def list_job_logs(params \\ %{}) do
    query = from(log in SysJobLog, order_by: [desc: log.start_time, desc: log.job_log_id])

    query =
      query
      |> filter_uuid(:job_id, params["jobId"] || params[:job_id])
      |> filter_contains(:job_name, params["jobName"] || params[:job_name])
      |> filter_contains(:job_group, params["jobGroup"] || params[:job_group])
      |> filter_contains(:invoke_target, params["invokeTarget"] || params[:invoke_target])
      |> filter_integer(:trigger_type, params["triggerType"] || params[:trigger_type])
      |> filter_integer(:status, params["status"] || params[:status])

    paginate(query, params, :job_log_id, &job_log_to_map/1)
  end

  defp list_job_logs_scoped(params, scope) do
    query =
      from(log in SysJobLog,
        join: job in SysJob,
        on: job.job_id == log.job_id,
        order_by: [desc: log.start_time, desc: log.job_log_id]
      )

    query = owner_filter(query, scope, :job)

    query =
      query
      |> filter_uuid(:job_id, params["jobId"] || params[:job_id])
      |> filter_contains(:job_name, params["jobName"] || params[:job_name])
      |> filter_contains(:job_group, params["jobGroup"] || params[:job_group])
      |> filter_contains(:invoke_target, params["invokeTarget"] || params[:invoke_target])
      |> filter_integer(:trigger_type, params["triggerType"] || params[:trigger_type])
      |> filter_integer(:status, params["status"] || params[:status])

    paginate(query, params, :job_log_id, &job_log_to_map/1)
  end

  @doc "在检查任务权限和资源范围后查询任务日志。"
  def list_job_logs(params, options) when is_map(params) and is_list(options) do
    with {:ok, scope} <- Authorization.authorize_read(options, "job:read") do
      {:ok, list_job_logs_scoped(params, scope)}
    end
  end

  def job_to_map(job) do
    %{
      "jobId" => job.job_id,
      "jobCode" => job.job_code || generated_code("job", job.job_id),
      "jobName" => job.job_name,
      "jobGroup" => job.job_group,
      "invokeTarget" => job.invoke_target,
      "jobParams" => job.job_params,
      "cronExpression" => job.cron_expression,
      "concurrent" => job.concurrent,
      "concurrentStr" => yes_or_no(job.concurrent),
      "status" => job.status,
      "statusStr" => job_status(job.status),
      "remark" => job.remark,
      "lastStatus" => job.last_status,
      "lastRunAt" => format_job_run_time(job.last_run_at),
      "createTime" => format_datetime(job.create_time)
    }
  end

  def job_log_to_map(log) do
    %{
      "jobLogId" => log.job_log_id,
      "jobId" => log.job_id,
      "jobCode" => log.job_code || generated_code("job", log.job_id || log.job_log_id),
      "jobName" => log.job_name,
      "jobGroup" => log.job_group,
      "invokeTarget" => log.invoke_target,
      "jobParams" => log.job_params,
      "cronExpression" => log.cron_expression,
      "triggerType" => log.trigger_type,
      "triggerTypeStr" => trigger_type(log.trigger_type),
      "status" => log.status,
      "statusStr" => log_status(log.status),
      "jobMessage" => log.job_message,
      "exceptionInfo" => log.exception_info,
      "startTime" => format_datetime(log.start_time),
      "endTime" => format_datetime(log.end_time),
      "durationMs" => log.duration_ms,
      "createTime" => format_datetime(log.create_time)
    }
  end

  defp normalize_attrs(attrs) do
    Enum.reduce(@job_attrs, %{}, fn {json_key, atom_key}, normalized ->
      cond do
        Map.has_key?(attrs, json_key) -> Map.put(normalized, atom_key, Map.get(attrs, json_key))
        Map.has_key?(attrs, atom_key) -> Map.put(normalized, atom_key, Map.get(attrs, atom_key))
        true -> normalized
      end
    end)
  end

  defp generated_code(prefix, id), do: prefix <> "-" <> String.replace(to_string(id), "-", "")

  defp positive_status(value) when value in [0, 1], do: {:ok, value}
  defp positive_status(value) when is_binary(value), do: parse_status(value)
  defp positive_status(_value), do: {:error, :invalid_status}

  defp parse_status(value) do
    case Integer.parse(value) do
      {status, ""} when status in [0, 1] -> {:ok, status}
      _ -> {:error, :invalid_status}
    end
  end

  defp paginate(query, params, count_field, mapper) do
    Pagination.page(query, params, count_field, mapper)
  end

  defp filter_contains(query, _field, value) when value in [nil, ""], do: query

  defp filter_contains(query, field, value) do
    pattern = "%" <> String.trim(to_string(value)) <> "%"
    where(query, [record], ilike(field(record, ^field), ^pattern))
  end

  defp filter_keyword(query, value) when value in [nil, ""], do: query

  defp filter_keyword(query, value) do
    pattern = "%" <> String.trim(to_string(value)) <> "%"

    where(
      query,
      [job],
      ilike(job.job_code, ^pattern) or
        ilike(job.job_name, ^pattern) or
        ilike(job.job_group, ^pattern) or
        ilike(job.invoke_target, ^pattern)
    )
  end

  defp filter_job_status(query, value) when value in [nil, ""], do: query

  defp filter_job_status(query, value) do
    case String.downcase(to_string(value)) do
      status when status in ["enabled", "active", "true", "1"] ->
        where(query, [job], job.status == 1)

      status when status in ["disabled", "inactive", "false", "0"] ->
        where(query, [job], job.status == 0)

      _ ->
        query
    end
  end

  defp filter_integer(query, _field, value) when value in [nil, ""], do: query

  defp filter_integer(query, field, value) do
    case Integer.parse(to_string(value)) do
      {number, ""} -> where(query, [record], field(record, ^field) == ^number)
      _ -> query
    end
  end

  defp filter_uuid(query, _field, value) when value in [nil, ""], do: query

  defp filter_uuid(query, field, value) do
    case Params.parse_uuid(value) do
      {:ok, uuid} -> where(query, [record], field(record, ^field) == ^uuid)
      :error -> query
    end
  end

  defp owner_filter(query, :all), do: query

  defp owner_filter(query, {:owner, owner_id}),
    do: where(query, [job], job.created_by == ^owner_id)

  defp owner_filter(query, :all, _joined_resource), do: query

  defp owner_filter(query, {:owner, owner_id}, :job),
    do: where(query, [_log, job], job.created_by == ^owner_id)

  defp parse_uuid(value) do
    case Params.parse_uuid(value) do
      {:ok, uuid} -> uuid
      :error -> nil
    end
  end

  defp yes_or_no(1), do: "是"
  defp yes_or_no(_value), do: "否"

  defp job_status(1), do: "正常"
  defp job_status(_value), do: "暂停"

  defp trigger_type(1), do: "自动调度"
  defp trigger_type(2), do: "手动执行"
  defp trigger_type(_value), do: "未知"

  defp log_status(0), do: "失败"
  defp log_status(1), do: "成功"
  defp log_status(2), do: "跳过"
  defp log_status(_value), do: "未知"

  defp format_datetime(nil), do: nil

  defp format_datetime(%DateTime{} = datetime),
    do: Calendar.strftime(datetime, "%Y-%m-%d %H:%M:%S")

  defp format_datetime(%NaiveDateTime{} = datetime),
    do: Calendar.strftime(datetime, "%Y-%m-%d %H:%M:%S")

  # lastRunAt 对外按 Native 的 Instant 格式返回，并明确标记 UTC 时区。
  defp format_job_run_time(nil), do: nil

  defp format_job_run_time(%DateTime{} = datetime), do: DateTime.to_iso8601(datetime)

  defp format_job_run_time(%NaiveDateTime{} = datetime),
    do: datetime |> DateTime.from_naive!("Etc/UTC") |> DateTime.to_iso8601()
end
