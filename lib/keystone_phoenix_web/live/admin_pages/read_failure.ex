defmodule KeystonePhoenixWeb.Live.AdminPages.ReadFailure do
  @moduledoc "Keeps transient read failures distinct from explicit authorization failures."

  import Phoenix.Component, only: [assign: 2, assign: 3]

  alias KeystonePhoenixWeb.Live.AdminEvents.ApiKeyExpiryTimer
  alias KeystonePhoenixWeb.Live.AdminEvents.OrganizationRoleSelection
  alias KeystonePhoenixWeb.Live.AdminPages.ApiKeys
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback
  alias KeystonePhoenixWeb.Live.AdminPages.Forms

  @doc "Cached data must not survive a denied or unavailable authorization decision."
  def authorization_failure?(reason) do
    reason in [
      :permission_denied,
      :data_scope_denied,
      :authorization_required,
      :authorization_unavailable,
      :forbidden
    ]
  end

  @doc "Apply read feedback; clear the affected cache only on authorization failure."
  def handle(socket, rows_key, feedback_key, reason, message, extra \\ []) do
    code = Feedback.code(Feedback.from_reason(feedback_reason(reason)))
    feedback = Feedback.error(code, message)
    socket = assign(socket, extra)

    socket =
      if authorization_failure?(reason) do
        clear(socket, rows_key, feedback)
      else
        socket
      end

    assign(socket, feedback_key, feedback)
  end

  defp feedback_reason(reason) when reason in [:authorization_required, :forbidden],
    do: :permission_denied

  defp feedback_reason(:authorization_unavailable), do: :service_unavailable
  defp feedback_reason(reason), do: reason

  defp clear(socket, :user_rows, _feedback) do
    socket
    |> assign(
      user_rows: [],
      user_total: 0,
      users_server_paged: true,
      selected_user_ids: [],
      user_form: Forms.empty_user_form()
    )
    |> reset_pages(["users"])
    |> close_modal(["user", "user-delete"])
  end

  defp clear(socket, :post_rows, _feedback) do
    socket
    |> assign(
      post_rows: [],
      post_total: 0,
      selected_post_ids: [],
      post_form: Forms.empty_post_form()
    )
    |> reset_pages(["posts"])
    |> close_modal(["post"])
  end

  defp clear(socket, :dept_rows, _feedback) do
    socket
    |> assign(dept_rows: [], dept_form: Forms.empty_dept_form())
    |> close_modal(["dept"])
  end

  defp clear(socket, :menu_rows, _feedback) do
    socket
    |> assign(menu_rows: [], menu_form: Forms.empty_menu_form(), menu_role_codes: [])
    |> close_modal(["menu"])
  end

  defp clear(socket, rows_key, feedback) when rows_key in [:role_rows, :role_page_rows] do
    socket
    |> OrganizationRoleSelection.clear_role_selection()
    |> assign(
      role_rows: [],
      role_page_rows: [],
      role_total: 0,
      role_directory_feedback: feedback,
      role_form: Forms.empty_role_form(),
      role_permission_query: "",
      role_permissions_feedback: nil,
      role_permissions_form: %{
        "roleId" => "",
        "roleName" => "",
        "permissions" => "",
        "loaded" => false
      }
    )
    |> reset_pages(["roles"])
    |> close_modal(["role", "role-delete", "role-permissions"])
  end

  defp clear(socket, :config_rows, _feedback) do
    socket
    |> assign(
      config_rows: [],
      config_total: 0,
      config_page_num: 1,
      config_form: Forms.empty_config_form()
    )
    |> reset_pages(["configs"])
    |> close_modal(["config"])
  end

  defp clear(socket, :notice_rows, _feedback) do
    socket
    |> assign(
      notice_rows: [],
      notice_total: 0,
      notice_retry_page: nil,
      selected_notice_ids: [],
      notice_form: Forms.empty_notice_form()
    )
    |> reset_pages(["notices"])
    |> close_modal(["notice"])
  end

  defp clear(socket, rows_key, _feedback) when rows_key in [:dict_type_rows, :dict_data_rows] do
    socket
    |> assign(
      dict_type_rows: [],
      dict_data_rows: [],
      dict_data_total: 0,
      selected_dict_type: "",
      dict_type_form: Forms.empty_dict_type_form(),
      dict_data_form: Forms.empty_dict_data_form()
    )
    |> reset_pages(["dict-data"])
    |> close_modal(["dict-type", "dict-data"])
  end

  defp clear(socket, :login_log_rows, _feedback) do
    socket
    |> assign(login_log_rows: [], login_log_total: 0)
    |> reset_pages(["login-logs"])
  end

  defp clear(socket, :operation_log_rows, _feedback) do
    socket
    |> assign(operation_log_rows: [], operation_log_total: 0)
    |> reset_pages(["operation-logs"])
  end

  defp clear(socket, rows_key, feedback) when rows_key in [:job_rows, :job_log_rows] do
    socket
    |> assign(
      job_rows: [],
      job_total: 0,
      selected_job_ids: [],
      selected_job_id: nil,
      selected_job: nil,
      job_form: Forms.empty_job_form(),
      job_log_rows: [],
      job_log_total: 0,
      job_log_loaded_page: nil,
      job_feedback: feedback,
      job_log_feedback: feedback
    )
    |> reset_pages(["jobs", "job-logs"])
    |> close_modal(["job", "job-delete"])
  end

  defp clear(socket, :api_key_rows, _feedback) do
    socket
    |> ApiKeyExpiryTimer.cancel()
    |> assign(
      api_key_rows: [],
      api_key_total: 0,
      api_key_form: ApiKeys.empty_form(),
      api_key_scope_query: "",
      issued_api_key: nil
    )
    |> reset_pages(["api-keys"])
    |> close_modal(["api-key"])
  end

  defp clear(socket, :profile_form, _feedback) do
    assign(socket,
      profile_form: Forms.empty_profile_form(),
      profile_baseline_form: Forms.empty_profile_form(),
      profile_loaded: false,
      profile_dirty: false,
      password_form: Forms.empty_password_form()
    )
  end

  defp clear(socket, rows_key, _feedback), do: assign(socket, rows_key, [])

  defp reset_pages(socket, panels) do
    pages = Enum.reduce(panels, socket.assigns[:page_nums] || %{}, &Map.put(&2, &1, 1))
    assign(socket, :page_nums, pages)
  end

  defp close_modal(socket, modals) do
    if socket.assigns[:active_modal] in modals,
      do: assign(socket, active_modal: nil),
      else: socket
  end
end
