defmodule KeystonePhoenix.Job.DefinitionPollingTest do
  use KeystonePhoenix.DataCase, async: false

  alias KeystonePhoenix.Job
  alias KeystonePhoenix.Job.{DefinitionPolling, Scheduler, SysJob}

  test "successful empty reads are reused for three minutes, including negative monotonic times" do
    assert {[], 170_000} = DefinitionPolling.poll(nil, -10_000, 180_000, fn -> [] end)

    for now <- -9_000..169_000//1_000 do
      assert {[], 170_000} =
               DefinitionPolling.poll(170_000, now, 180_000, fn ->
                 flunk("an empty cache hit must not query")
               end)
    end

    assert {[], 350_000} = DefinitionPolling.poll(170_000, 170_000, 180_000, fn -> [] end)
  end

  test "enabled definitions are always reloaded and read failures are not cached" do
    job = %SysJob{status: 1}

    assert {[^job], nil} = DefinitionPolling.poll(nil, 0, 180_000, fn -> [job] end)
    assert {[], 181_000} = DefinitionPolling.poll(nil, 1_000, 180_000, fn -> [] end)

    assert_raise RuntimeError, "database unavailable", fn ->
      DefinitionPolling.poll(181_000, 181_000, 180_000, fn ->
        raise "database unavailable"
      end)
    end

    assert {[^job], nil} = DefinitionPolling.poll(181_000, 182_000, 180_000, fn -> [job] end)
  end

  test "real scheduler suppresses repeated empty SQL reads and wakes after enabling a job" do
    Repo.update_all(SysJob, set: [status: 0])
    set_interval(:job_scheduler_interval_ms, 60_000)
    set_interval(:job_scheduler_empty_interval_ms, 180_000)

    scheduler = start_supervised!(Scheduler)
    assert :ok = DefinitionPolling.subscribe()

    handler = {__MODULE__, make_ref()}

    :ok =
      :telemetry.attach(
        handler,
        [:keystone_phoenix, :repo, :query],
        &__MODULE__.count_poll/4,
        {scheduler, self()}
      )

    on_exit(fn -> :telemetry.detach(handler) end)

    assert is_integer(tick(scheduler).empty_poll_until)
    assert_receive :definition_read

    for _ <- 1..10, do: tick(scheduler)
    refute_received :definition_read

    options = options()

    assert {:ok, job} = Job.create_job(attrs(0), options)
    refute_received :job_definitions_changed
    tick(scheduler)
    refute_received :definition_read

    assert {:ok, _enabled} = Job.update_job_status(job.job_id, 1, options)
    assert_receive :job_definitions_changed

    assert is_nil(tick(scheduler).empty_poll_until)
    assert_receive :definition_read
    assert is_nil(tick(scheduler).empty_poll_until)
    assert_receive :definition_read

    assert {:ok, _disabled} = Job.update_job_status(job.job_id, 0, options)
    assert is_integer(tick(scheduler).empty_poll_until)
    assert_receive :definition_read

    # Simulate a writer bypassing the application. Periodic reconciliation
    # discovers it even when no local invalidation was delivered.
    Repo.update_all(from(j in SysJob, where: j.job_id == ^job.job_id), set: [status: 1])
    assert is_integer(tick(scheduler).empty_poll_until)
    refute_received :definition_read

    :sys.replace_state(scheduler, fn state ->
      %{state | empty_poll_until: System.monotonic_time(:millisecond)}
    end)

    assert is_nil(tick(scheduler).empty_poll_until)
    assert_receive :definition_read
  end

  test "successful enabled creates and updates notify, while denied or disabled writes do not" do
    assert :ok = DefinitionPolling.subscribe()
    options = options()

    assert {:ok, job} = Job.create_job(attrs(1), options)
    assert_receive :job_definitions_changed

    assert {:ok, _job} = Job.update_job(job.job_id, attrs(1), options)
    assert_receive :job_definitions_changed

    assert {:error, :authorization_required} = Job.create_job(attrs(1), [])
    refute_received :job_definitions_changed

    assert {:ok, _job} = Job.update_job(job.job_id, attrs(0), options)
    refute_received :job_definitions_changed
  end

  def count_poll(_event, _measurements, metadata, {scheduler, test}) do
    if self() == scheduler and metadata[:source] == "sys_job" and
         String.starts_with?(metadata[:query] || "", "SELECT") do
      send(test, :definition_read)
    end
  end

  defp tick(scheduler) do
    send(scheduler, :tick)
    :sys.get_state(scheduler)
  end

  defp set_interval(key, value) do
    previous = Application.fetch_env(:keystone_phoenix, key)
    Application.put_env(:keystone_phoenix, key, value)

    on_exit(fn ->
      case previous do
        {:ok, value} -> Application.put_env(:keystone_phoenix, key, value)
        :error -> Application.delete_env(:keystone_phoenix, key)
      end
    end)
  end

  defp options do
    [
      authorization: %{
        principal: %{
          data_scope: "TENANT",
          permissions: ~w(job:create job:update job:update-status)
        }
      }
    ]
  end

  defp attrs(status) do
    %{
      "jobName" => "definition polling test",
      "jobGroup" => "test",
      "invokeTarget" => "demoJobTask.printHeartbeat()",
      # Valid fields but no matching calendar date; keep query counting
      # independent of task execution and the wall clock.
      "cronExpression" => "0 0 0 31 2 *",
      "concurrent" => 0,
      "status" => status
    }
  end
end
