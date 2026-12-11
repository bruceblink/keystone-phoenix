defmodule KeystonePhoenixWeb.Live.AdminEvents.AsyncJobs do
  @moduledoc "处理当前会话发起的异步任务结果，并按当前授权刷新任务和日志。"

  import Phoenix.Component, only: [assign: 2]

  alias KeystonePhoenix.Job
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback
  alias KeystonePhoenixWeb.Live.AdminReadSupport
  alias KeystonePhoenixWeb.Live.AdminSupport, as: Support

  @denied_reasons [:permission_denied, :data_scope_denied, :authorization_required]

  # 仅消费本次登录仍登记的请求；注销会清除登记，重复完成消息也不会再次刷新。
  def handle_info(request, job_id, result, socket) do
    pending = socket.assigns[:pending_admin_jobs] || %{}

    case Map.fetch(pending, request) do
      {:ok, ^job_id} ->
        socket
        |> assign(pending_admin_jobs: Map.delete(pending, request))
        |> refresh(job_id, result)

      _ ->
        {:noreply, socket}
    end
  end

  defp refresh(socket, job_id, result) do
    # 任务所有权可能在执行期间变化，只有当前仍能读取目标的主体才能看到执行结果。
    feedback =
      case read_job(socket, job_id) do
        {:ok, _job} -> result_feedback(result)
        {:error, reason} -> Support.read_error_feedback(reason, "任务执行结果暂不可读取")
      end

    socket =
      socket
      |> assign(job_feedback: feedback)
      |> refresh_jobs()
      |> refresh_selected_job(job_id)

    {:noreply, socket}
  end

  defp read_job(socket, job_id) do
    Job.get_job(job_id, Support.authorization_options(socket))
  rescue
    _error -> {:error, :service_unavailable}
  end

  defp refresh_jobs(socket) do
    page = get_in(socket.assigns, [:page_nums, "jobs"]) || 1
    size = get_in(socket.assigns, [:page_sizes, "jobs"]) || 20

    params =
      Map.merge(socket.assigns[:job_filter] || %{}, %{"pageNum" => page, "pageSize" => size})

    case AdminReadSupport.jobs_page(socket, params) do
      {:ok, result} ->
        assign(socket, job_rows: result.rows, job_total: result.total)

      {:error, reason} when reason in @denied_reasons ->
        assign(socket,
          job_rows: [],
          job_total: 0,
          selected_job_ids: [],
          job_feedback: Support.read_error_feedback(reason, "没有任务读取权限")
        )

      {:error, reason} ->
        assign(socket, job_feedback: Support.read_error_feedback(reason, "任务列表读取失败，请重试"))
    end
  end

  defp refresh_selected_job(socket, completed_job_id) do
    case socket.assigns[:selected_job_id] do
      job_id when is_binary(job_id) and job_id != "" ->
        page = get_in(socket.assigns, [:page_nums, "job-logs"]) || 1
        size = get_in(socket.assigns, [:page_sizes, "job-logs"]) || 50
        params = %{"jobId" => job_id, "pageNum" => page, "pageSize" => size}

        with {:ok, job} <- read_job(socket, job_id),
             {:ok, logs} <- AdminReadSupport.job_logs_page(socket, params) do
          assign(socket,
            selected_job: Job.job_to_map(job),
            job_log_rows: logs.rows,
            job_log_total: logs.total,
            job_log_loaded_page: page,
            job_log_feedback: nil
          )
        else
          {:error, reason} when reason in @denied_reasons or reason == :not_found ->
            clear_detail(socket, reason)

          {:error, reason} ->
            assign(socket,
              job_log_feedback: Support.read_error_feedback(reason, "任务日志读取失败，请重试")
            )
        end

      _ ->
        refresh_completed_job_logs(socket, completed_job_id)
    end
  end

  # 未打开详情时保留任务完成自动刷新行为，但只读取本次任务的授权日志。
  defp refresh_completed_job_logs(socket, job_id) do
    size = get_in(socket.assigns, [:page_sizes, "job-logs"]) || 50
    params = %{"jobId" => job_id, "pageNum" => 1, "pageSize" => size}

    with {:ok, _job} <- read_job(socket, job_id),
         {:ok, logs} <- AdminReadSupport.job_logs_page(socket, params) do
      assign(socket,
        job_log_rows: logs.rows,
        job_log_total: logs.total,
        job_log_loaded_page: nil,
        job_log_feedback: nil
      )
    else
      {:error, reason} ->
        assign(socket,
          job_log_rows: [],
          job_log_total: 0,
          job_log_loaded_page: nil,
          job_log_feedback: Support.read_error_feedback(reason, "任务日志读取失败，请重试")
        )
    end
  end

  defp clear_detail(socket, reason) do
    assign(socket,
      selected_job: nil,
      selected_job_id: nil,
      job_log_rows: [],
      job_log_total: 0,
      job_log_loaded_page: nil,
      job_log_feedback: Support.read_error_feedback(reason, "任务详情不可读取")
    )
  end

  defp result_feedback(:ok), do: "任务已执行并写入运行日志"
  defp result_feedback({:skipped, :already_running}), do: "任务正在执行，本次触发已跳过"

  defp result_feedback({:error, :not_found}),
    do: Feedback.error(:resource_not_found, "找不到指定任务")

  defp result_feedback({:error, reason}),
    do: Feedback.error(Feedback.code(Feedback.from_reason(reason)), "任务执行失败，请检查运行日志")

  defp result_feedback(_result),
    do: Feedback.error(:internal_error, "任务状态未知，请检查运行日志")
end
