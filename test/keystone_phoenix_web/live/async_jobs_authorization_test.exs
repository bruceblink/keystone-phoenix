defmodule KeystonePhoenixWeb.Live.AsyncJobsAuthorizationTest do
  use KeystonePhoenix.DataCase, async: false

  alias KeystonePhoenix.Identity
  alias KeystonePhoenix.Job
  alias KeystonePhoenix.Job.Runner
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.User.SysUser
  alias KeystonePhoenixWeb.Live.AdminEvents.AsyncJobs

  test "job completion refreshes only current owner data and the selected job logs" do
    owner = create_user()
    other = create_user()
    own_job = create_job(owner, "owner")
    other_job = create_job(other, "other")
    assert :ok = Runner.record_skip(own_job, 2, "own run")
    assert :ok = Runner.record_skip(other_job, 2, "other run")

    request = make_ref()
    socket = completion_socket(owner, own_job.job_id, request, "OWNER")
    assert {:noreply, result} = AsyncJobs.handle_info(request, own_job.job_id, :ok, socket)

    assert result.assigns.pending_admin_jobs == %{}
    assert result.assigns.job_total == 1
    assert Enum.map(result.assigns.job_rows, & &1["jobId"]) == [own_job.job_id]
    assert result.assigns.job_log_total == 1
    assert Enum.map(result.assigns.job_log_rows, & &1["jobId"]) == [own_job.job_id]
    assert result.assigns.selected_job["jobId"] == own_job.job_id
    assert result.assigns.job_feedback == "任务已执行并写入运行日志"
    assert {:noreply, ^result} = AsyncJobs.handle_info(request, own_job.job_id, :ok, result)
  end

  test "completion without an open detail refreshes only the completed job logs" do
    owner = create_user()
    other = create_user()
    completed = create_job(owner, "completed")
    another = create_job(owner, "another")
    foreign = create_job(other, "foreign")

    assert :ok = Runner.record_skip(completed, 2, "completed run")
    assert :ok = Runner.record_skip(another, 2, "another run")
    assert :ok = Runner.record_skip(foreign, 2, "foreign run")

    request = make_ref()

    socket =
      owner
      |> completion_socket(completed.job_id, request, "OWNER")
      |> Phoenix.Component.assign(selected_job_id: nil, selected_job: nil)

    assert {:noreply, result} = AsyncJobs.handle_info(request, completed.job_id, :ok, socket)

    assert result.assigns.job_total == 2
    assert result.assigns.job_log_total == 1
    assert Enum.map(result.assigns.job_log_rows, & &1["jobId"]) == [completed.job_id]
    assert result.assigns.selected_job_id == nil
    assert result.assigns.selected_job == nil
    assert result.assigns.job_log_loaded_page == nil
    assert result.assigns.job_feedback == "任务已执行并写入运行日志"
  end

  test "an unregistered or mismatched completion cannot update another login" do
    owner = create_user()
    job_id = Identity.v7()
    request = make_ref()
    socket = completion_socket(owner, job_id, request, "OWNER")

    assert {:noreply, ^socket} = AsyncJobs.handle_info(make_ref(), job_id, :ok, socket)

    assert {:noreply, ^socket} =
             AsyncJobs.handle_info(request, Identity.v7(), :ok, socket)
  end

  test "a completion after scope denial clears stale job list and detail" do
    owner = create_user()
    job = create_job(owner, "denied")
    request = make_ref()

    socket = completion_socket(owner, job.job_id, request, "SELF")

    assert {:noreply, result} = AsyncJobs.handle_info(request, job.job_id, :ok, socket)

    assert result.assigns.job_rows == []
    assert result.assigns.job_total == 0
    assert result.assigns.selected_job == nil
    assert result.assigns.selected_job_id == nil
    assert result.assigns.job_log_rows == []
    assert result.assigns.job_log_total == 0
    assert result.assigns.pending_admin_jobs == %{}
  end

  defp completion_socket(owner, job_id, request, scope) do
    %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: %{user_id: owner.user_id, data_scope: scope},
        permissions: ["permission:manage", "job:read"],
        pending_admin_jobs: %{request => job_id},
        job_rows: [%{"jobId" => job_id}],
        job_total: 1,
        job_filter: %{},
        selected_job_ids: [job_id],
        selected_job_id: job_id,
        selected_job: %{"jobId" => job_id},
        job_log_rows: [%{"jobId" => job_id}],
        job_log_total: 1,
        job_feedback: nil,
        page_nums: %{"jobs" => 1, "job-logs" => 1},
        page_sizes: %{"jobs" => 20, "job-logs" => 50}
      }
    }
  end

  defp create_user do
    %SysUser{}
    |> SysUser.create_changeset(%{
      username: "async_job_#{System.unique_integer([:positive])}",
      password: "Strong!123"
    })
    |> Repo.insert!()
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
          "jobGroup" => "async-scope",
          "invokeTarget" => "demoJobTask.printHeartbeat()",
          "cronExpression" => "*/5 * * * * *",
          "concurrent" => 0,
          "status" => 0
        },
        options
      )

    job
  end
end
