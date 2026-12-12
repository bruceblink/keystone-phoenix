defmodule KeystonePhoenixWeb.Live.AdminSystemListReadFailureTest do
  use KeystonePhoenix.DataCase, async: false

  import KeystonePhoenixWeb.LiveAuthenticationTestSupport, only: [create_scoped_user: 0]

  alias KeystonePhoenixWeb.Live.AdminEvents.Config
  alias KeystonePhoenixWeb.Live.AdminEvents.Notices
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback
  alias KeystonePhoenixWeb.Live.AdminPages.Forms
  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure

  test "real paginated reads clear previously cached configuration and notice data on denial" do
    {actor, _role} = create_scoped_user()
    socket = cached_socket(actor)

    assert {:noreply, config} =
             Config.handle_event("paginate-configs", %{"page" => "3"}, socket)

    assert config.assigns.config_rows == []
    assert config.assigns.config_total == 0
    assert config.assigns.config_page_num == 1
    assert config.assigns.config_form == Forms.empty_config_form()
    assert config.assigns.active_modal == nil
    assert Feedback.code(config.assigns.config_feedback) == "permission_denied"
    assert config.assigns.notice_rows == socket.assigns.notice_rows

    socket = Phoenix.Component.assign(socket, active_modal: "notice")

    assert {:noreply, notice} =
             Notices.handle_event("paginate-notices", %{"page" => "3"}, socket)

    assert notice.assigns.notice_rows == []
    assert notice.assigns.notice_total == 0
    assert notice.assigns.selected_notice_ids == []
    assert notice.assigns.notice_form == Forms.empty_notice_form()
    assert notice.assigns.notice_retry_page == nil
    assert notice.assigns.page_nums["notices"] == 1
    assert notice.assigns.active_modal == nil
    assert Feedback.code(notice.assigns.notice_feedback) == "permission_denied"
    assert Feedback.message(notice.assigns.notice_feedback) =~ "已清空旧列表"
    assert notice.assigns.config_rows == socket.assigns.config_rows
  end

  test "ordinary read failures keep previous rows but unavailable authorization clears them" do
    socket = cached_socket(%{})

    for {rows_key, feedback_key} <- [
          {:config_rows, :config_feedback},
          {:notice_rows, :notice_feedback}
        ] do
      failed = ReadFailure.handle(socket, rows_key, feedback_key, :service_unavailable, "读取失败")
      assert failed.assigns[rows_key] == socket.assigns[rows_key]
      assert failed.assigns.page_nums == socket.assigns.page_nums

      rejected =
        ReadFailure.handle(socket, rows_key, feedback_key, :authorization_unavailable, "读取失败")

      assert rejected.assigns[rows_key] == []
      assert Feedback.code(rejected.assigns[feedback_key]) == "service_unavailable"
    end
  end

  defp cached_socket(actor) do
    %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: actor,
        permissions: [],
        active_modal: "config",
        config_rows: [%{"configId" => "old-config"}],
        config_total: 4,
        config_page_num: 2,
        config_page_size: 20,
        config_form: %{"configId" => "old-config"},
        config_filter: %{"keyword" => "keep"},
        notice_rows: [%{"noticeId" => "old-notice"}],
        notice_total: 4,
        selected_notice_ids: ["old-notice"],
        notice_retry_page: 2,
        notice_form: %{"noticeId" => "old-notice"},
        notice_filter: %{"title" => "keep", "published" => "all"},
        page_nums: %{"configs" => 2, "notices" => 2},
        page_sizes: %{"configs" => 20, "notices" => 20}
      }
    }
  end
end
