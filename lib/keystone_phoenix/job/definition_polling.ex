defmodule KeystonePhoenix.Job.DefinitionPolling do
  @moduledoc "Bounded negative caching for scheduler definitions and post-write wakeups."

  require Logger

  alias KeystonePhoenix.Job.SysJob

  @pubsub KeystonePhoenix.PubSub
  @topic "keystone:job-definitions"

  @doc "Only successful empty reads are cached. Enabled rows and failures are never cached."
  def poll(empty_until, now_ms, _interval_ms, _loader)
      when is_integer(empty_until) and now_ms < empty_until,
      do: {[], empty_until}

  def poll(_empty_until, now_ms, interval_ms, loader) do
    case loader.() do
      [] -> {[], now_ms + interval_ms}
      jobs when is_list(jobs) -> {jobs, nil}
    end
  end

  def subscribe, do: Phoenix.PubSub.subscribe(@pubsub, @topic)

  @doc "Wake the scheduler after a successful write that may make an enabled job visible."
  def notify_enabled({:ok, %SysJob{status: 1}} = result) do
    case Phoenix.PubSub.broadcast(@pubsub, @topic, :job_definitions_changed) do
      :ok -> result
      {:error, reason} -> warn_and_return(result, reason)
    end
  rescue
    error -> warn_and_return(result, error)
  catch
    :exit, reason -> warn_and_return(result, reason)
  end

  def notify_enabled(result), do: result

  # A notification failure must not change the outcome of an already successful
  # database write. Periodic reconciliation remains the recovery mechanism.
  defp warn_and_return(result, reason) do
    Logger.warning("scheduled job definition notification failed: #{inspect(reason)}")
    result
  end
end
