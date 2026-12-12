defmodule KeystonePhoenixWeb.Live.AdminJobReadFailureTest do
  use KeystonePhoenix.DataCase, async: false

  import KeystonePhoenixWeb.LiveAuthenticationTestSupport, only: [create_scoped_user: 0]

  alias KeystonePhoenix.Job
  alias KeystonePhoenix.Job.Runner
  alias KeystonePhoenix.Repo
  alias KeystonePhoenixWeb.Live.AdminEvents.AsyncJobs
  alias KeystonePhoenixWeb.Live.AdminEvents.Operations
  alias KeystonePhoenixWeb.Live.AdminEvents.OperationsDeepLinks
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback
  alias KeystonePhoenixWeb.Live.AdminPages.Forms
  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure

  test "all task reads invalidate stale state after permission or resource scope denial" do
    {actor, _role} = create_scoped_user()
    job = create_job(actor, "denied")
    socket = cached_socket(actor, job, "ALL", [])

    for {scope, permissions, code} <- [
          {"ALL", [], "permission_denied"},
          {"SELF", ["job:read"], "data_scope_denied"}
        ] do
      denied =
        Phoenix.Component.assign(socket,
          current_user: %{user_id: actor.user_id, data_scope: scope},
          permissions: permissions
        )

      for {event, params} <- [
            {"refresh-jobs", %{}},
            {"filter-jobs", %{"jobKeyword" => "fixture"}},
            {"paginate-jobs", %{"page" => "3"}},
            {"select-job", %{"job-id" => job.job_id}},
            {"refresh-job-logs", %{}},
            {"paginate-job-logs", %{"page" => "3"}}
          ] do
        assert {:noreply, rejected} = Operations.handle_event(event, params, denied)
        assert_cleared(rejected, code)
      end

      assert {:noreply, rejected} = OperationsDeepLinks.restore_jobs_from_deep_link(denied)
      assert_cleared(rejected, code)

      request = make_ref()
      pending = Phoenix.Component.assign(denied, pending_admin_jobs: %{request => job.job_id})
      assert {:noreply, rejected} = AsyncJobs.handle_info(request, job.job_id, :ok, pending)
      assert_cleared(rejected, code)
      assert rejected.assigns.pending_admin_jobs == %{}
    end
  end

  test "owner transfer invalidates selected detail and logs without discarding another cached job" do
    {actor, _role} = create_scoped_user()
    {other, _role} = create_scoped_user()
    job = create_job(actor, "transferred")
    retained = create_job(actor, "retained")
    assert :ok = Runner.record_skip(job, 2, "old log")

    socket = cached_socket(actor, job, "OWNER", ["job:read", "job:update"])

    socket =
      Phoenix.Component.assign(socket,
        job_rows: [Job.job_to_map(job), Job.job_to_map(retained)],
        job_total: 2,
        selected_job_ids: [job.job_id, retained.job_id]
      )

    assert {:ok, %{rows: [_]}} =
             Job.list_job_logs(%{"jobId" => job.job_id},
               authorization: %{
                 principal: %{
                   user_id: actor.user_id,
                   data_scope: "OWNER",
                   permissions: ["job:read"]
                 }
               }
             )

    Repo.update!(Ecto.Changeset.change(job, created_by: other.user_id))

    for {event, params} <- [
          {"refresh-job-logs", %{}},
          {"paginate-job-logs", %{"page" => "2"}}
        ] do
      assert {:noreply, rejected} = Operations.handle_event(event, params, socket)
      assert rejected.assigns.selected_job == nil
      assert rejected.assigns.selected_job_id == job.job_id
      assert rejected.assigns.job_log_rows == []
      assert rejected.assigns.job_log_total == 0
      assert rejected.assigns.job_log_loaded_page == nil
      assert rejected.assigns.job_rows == [Job.job_to_map(retained)]
      assert rejected.assigns.job_total == 1
      assert rejected.assigns.selected_job_ids == [retained.job_id]
      assert rejected.assigns.job_form == Forms.empty_job_form()
      assert rejected.assigns.active_modal == nil
      assert Feedback.code(rejected.assigns.job_log_feedback) == "resource_not_found"
    end

    assert {:noreply, rejected} =
             Operations.handle_event("edit-job", %{"job-id" => job.job_id}, socket)

    assert rejected.assigns.job_rows == [Job.job_to_map(retained)]
    assert rejected.assigns.job_form == Forms.empty_job_form()
    assert Feedback.code(rejected.assigns.job_feedback) == "resource_not_found"

    # 即使缓存详情及日志页码与深链接一致，也不能跳过当前任务授权。
    socket =
      Phoenix.Component.assign(socket,
        page_nums: %{"jobs" => 1, "job-logs" => 2, "configs" => 3}
      )

    assert {:noreply, restored} = OperationsDeepLinks.restore_jobs_from_deep_link(socket)
    assert restored.assigns.job_rows == [Job.job_to_map(retained)]
    assert restored.assigns.job_total == 1
    assert restored.assigns.selected_job == nil
    assert restored.assigns.job_log_rows == []
    assert Feedback.code(restored.assigns.job_log_feedback) == "resource_not_found"
  end

  test "ordinary storage failure retains the task state while unavailable authorization clears it" do
    {actor, _role} = create_scoped_user()
    job = create_job(actor, "storage")
    socket = cached_socket(actor, job, "OWNER", ["job:read"])

    failed =
      ReadFailure.handle(socket, :job_log_rows, :job_log_feedback, :service_unavailable, "读取失败")

    assert failed.assigns.job_rows == socket.assigns.job_rows
    assert failed.assigns.selected_job == socket.assigns.selected_job
    assert failed.assigns.job_log_rows == socket.assigns.job_log_rows
    assert failed.assigns.page_nums == socket.assigns.page_nums

    rejected =
      ReadFailure.handle(
        socket,
        :job_log_rows,
        :job_log_feedback,
        :authorization_unavailable,
        "读取失败"
      )

    assert_cleared(rejected, "service_unavailable")
  end

  defp assert_cleared(socket, code) do
    assert socket.assigns.job_rows == []
    assert socket.assigns.job_total == 0
    assert socket.assigns.selected_job_ids == []
    assert socket.assigns.selected_job_id == nil
    assert socket.assigns.selected_job == nil
    assert socket.assigns.job_form == Forms.empty_job_form()
    assert socket.assigns.job_log_rows == []
    assert socket.assigns.job_log_total == 0
    assert socket.assigns.job_log_loaded_page == nil
    assert socket.assigns.active_modal == nil
    assert socket.assigns.page_nums == %{"jobs" => 1, "job-logs" => 1, "configs" => 3}
    assert socket.assigns.config_rows == [%{"configId" => "keep"}]
    assert Feedback.code(socket.assigns.job_feedback) == code
    assert Feedback.code(socket.assigns.job_log_feedback) == code
  end

  defp create_job(user, name) do
    options = [
      authorization: %{
        principal: %{user_id: user.user_id, data_scope: "OWNER", permissions: ["job:create"]}
      }
    ]

    {:ok, job} =
      Job.create_job(
        %{
          "jobName" => name,
          "jobGroup" => "read-boundary",
          "invokeTarget" => "demoJobTask.printHeartbeat()",
          "cronExpression" => "*/5 * * * * *",
          "concurrent" => 0,
          "status" => 0
        },
        options
      )

    job
  end

  defp cached_socket(actor, job, scope, permissions) do
    %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: %{user_id: actor.user_id, data_scope: scope},
        permissions: permissions,
        active_modal: "job",
        job_rows: [Job.job_to_map(job)],
        job_total: 1,
        selected_job_ids: [job.job_id],
        selected_job_id: job.job_id,
        selected_job: Job.job_to_map(job),
        job_form: Job.job_to_map(job),
        job_filter: %{"keyword" => ""},
        job_log_rows: [%{"jobId" => job.job_id}],
        job_log_total: 1,
        job_log_loaded_page: 2,
        job_feedback: nil,
        job_log_feedback: nil,
        config_rows: [%{"configId" => "keep"}],
        page_nums: %{"jobs" => 2, "job-logs" => 2, "configs" => 3},
        page_sizes: %{"jobs" => 20, "job-logs" => 50}
      }
    }
  end
end
