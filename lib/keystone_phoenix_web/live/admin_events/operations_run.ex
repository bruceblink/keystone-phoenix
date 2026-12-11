defmodule KeystonePhoenixWeb.Live.AdminEvents.OperationsRun do
  @moduledoc "处理手动执行任务的校验、后台启动和结果审计。"

  import Phoenix.Component, only: [assign: 2]

  alias KeystonePhoenix.Job
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback
  alias KeystonePhoenixWeb.Live.AdminSupport, as: Support
  alias KeystonePhoenixWeb.Live.OperationAudit

  @doc "核对任务状态与数据范围，再由后台任务执行。"
  def handle(socket, job_id) do
    if Support.permission_socket?(socket, "job:run") do
      case Job.get_job(job_id, Support.authorization_options(socket, "job:read")) do
        {:ok, %{status: 0}} ->
          reject(socket, job_id, :resource_conflict, "任务已暂停，无法手动执行")

        {:ok, _job} ->
          start(socket, job_id)

        {:error, :not_found} ->
          reject(socket, job_id, :resource_not_found, "找不到指定任务")

        {:error, :data_scope_denied} ->
          reject(socket, job_id, :data_scope_denied, "没有数据权限")

        {:error, :permission_denied} ->
          reject(socket, job_id, :permission_denied, "没有操作权限")

        {:error, _reason} ->
          reject(socket, job_id, :service_unavailable, "任务暂不可用，请重试")
      end
    else
      {:noreply, socket}
    end
  end

  # 执行进程只持有授权选项和审计身份。即使页面关闭，任务仍记录实际结果。
  defp start(socket, job_id) do
    live_view = self()
    authorizer = Support.authorization_options(socket, "job:run")
    actor = OperationAudit.actor_context(socket)
    request = make_ref()

    case Task.Supervisor.start_child(KeystonePhoenix.JobTaskSupervisor, fn ->
           result = Job.run_job(job_id, authorizer)
           OperationAudit.record(result, actor, {"job", "run"}, job_id)
           send(live_view, {:admin_job_finished, request, job_id, result})
         end) do
      {:ok, _pid} ->
        pending = Map.put(socket.assigns[:pending_admin_jobs] || %{}, request, job_id)

        {:noreply,
         assign(socket,
           pending_admin_jobs: pending,
           job_feedback: "任务已提交，执行结果将自动刷新"
         )}

      {:error, _reason} ->
        reject(socket, job_id, :service_unavailable, "任务无法启动，请稍后重试")
    end
  end

  defp reject(socket, job_id, code, message) do
    OperationAudit.record({:error, code}, socket, {"job", "run"}, job_id)
    {:noreply, assign(socket, job_feedback: Feedback.error(code, message))}
  end
end
