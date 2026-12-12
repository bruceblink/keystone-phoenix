defmodule KeystonePhoenixWeb.Live.AdminEvents.OperationsSelection do
  @moduledoc "处理任务删除及授权读取失败后的当前详情状态。"

  import Phoenix.Component, only: [assign: 2]

  alias KeystonePhoenixWeb.Live.AdminPages.Forms
  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure

  @doc "清理明确拒绝的任务缓存；单个目标不可见时只移除该目标的数据。"
  def read_failure(socket, job_id, feedback_key, reason, message) do
    socket =
      if reason == :not_found do
        remove_missing_target(socket, job_id)
      else
        socket
      end

    rows_key = if feedback_key == :job_feedback, do: :job_rows, else: :job_log_rows
    ReadFailure.handle(socket, rows_key, feedback_key, reason, message)
  end

  defp remove_missing_target(socket, job_id) do
    rows = socket.assigns[:job_rows] || []
    visible = Enum.reject(rows, &(to_string(&1["jobId"]) == to_string(job_id)))
    selected = socket.assigns[:selected_job_ids] || []
    remaining = Enum.reject(selected, &(to_string(&1) == to_string(job_id)))

    socket =
      assign(socket,
        job_rows: visible,
        job_total:
          max((socket.assigns[:job_total] || length(rows)) - length(rows) + length(visible), 0),
        selected_job_ids: remaining
      )

    socket =
      if socket.assigns[:selected_job_id] == job_id or
           get_in(socket.assigns, [:selected_job, "jobId"]) == job_id do
        assign(socket,
          selected_job: nil,
          job_log_rows: [],
          job_log_total: 0,
          job_log_loaded_page: nil
        )
      else
        socket
      end

    # 保留请求的任务 ID 供重试，但不保留旧详情、日志或编辑表单。
    cond do
      get_in(socket.assigns, [:job_form, "jobId"]) == job_id ->
        socket = assign(socket, job_form: Forms.empty_job_form())

        if socket.assigns[:active_modal] == "job",
          do: assign(socket, active_modal: nil),
          else: socket

      selected != remaining and socket.assigns[:active_modal] == "job-delete" ->
        assign(socket, active_modal: nil)

      true ->
        socket
    end
  end

  # 删除当前查看的任务时，清除详情、日志和深链接；删除其他任务时保留当前详情。
  def clear_deleted_job_detail(socket, deleted_ids) do
    selected_job_id = socket.assigns[:selected_job_id]

    if selected_job_id &&
         Enum.any?(deleted_ids, &(to_string(&1) == to_string(selected_job_id))) do
      assign(socket,
        selected_job_id: nil,
        selected_job: nil,
        job_log_rows: [],
        job_log_total: 0,
        job_log_loaded_page: nil,
        job_log_feedback: nil,
        page_nums: Map.put(socket.assigns.page_nums, "job-logs", 1)
      )
    else
      socket
    end
  end
end
