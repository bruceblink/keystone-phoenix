defmodule KeystonePhoenixWeb.Live.AdminDetailReadFailureTest do
  use ExUnit.Case, async: true

  alias KeystonePhoenixWeb.Live.AdminEvents.ResourceDetails
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback
  alias KeystonePhoenixWeb.Live.AdminPages.Forms
  alias KeystonePhoenixWeb.Live.AdminSupport

  test "detail authorization failures invalidate the whole resource cache" do
    for reason <- [
          :permission_denied,
          :data_scope_denied,
          :authorization_required,
          :authorization_unavailable,
          :forbidden
        ] do
      socket = cached_socket()
      rejected = ResourceDetails.reject(socket, :config, "old", reason)
      assert rejected.assigns.config_rows == []
      assert rejected.assigns.config_total == 0
      assert rejected.assigns.config_page_num == 1
      assert rejected.assigns.config_form == Forms.empty_config_form()
      assert rejected.assigns.page_nums["configs"] == 1
      assert rejected.assigns.active_modal == nil
      assert rejected.assigns.notice_rows == socket.assigns.notice_rows

      if reason == :authorization_unavailable do
        assert Feedback.code(rejected.assigns.config_feedback) == "service_unavailable"
      end
    end
  end

  test "target disappearance and ordinary failure do not remove unrelated records" do
    socket = cached_socket()
    missing = ResourceDetails.reject(socket, :config, "old", :not_found)
    assert missing.assigns.config_rows == [%{"configId" => "keep"}]
    assert missing.assigns.config_total == 1

    failed = ResourceDetails.reject(socket, :config, "old", :service_unavailable)
    assert failed.assigns.config_rows == socket.assigns.config_rows
    assert failed.assigns.config_total == socket.assigns.config_total
    assert failed.assigns.page_nums == socket.assigns.page_nums
  end

  test "profile authorization failure clears the previous profile and password draft" do
    socket = cached_socket()
    failed = AdminSupport.profile_read_failure(socket, :service_unavailable, "读取失败")
    assert failed.assigns.profile_form == socket.assigns.profile_form
    assert failed.assigns.profile_loaded

    rejected = AdminSupport.profile_read_failure(socket, :authorization_unavailable, "读取失败")
    assert rejected.assigns.profile_form == Forms.empty_profile_form()
    assert rejected.assigns.profile_baseline_form == Forms.empty_profile_form()
    assert rejected.assigns.password_form == Forms.empty_password_form()
    refute rejected.assigns.profile_loaded
    refute rejected.assigns.profile_dirty
    assert rejected.assigns.config_rows == socket.assigns.config_rows
  end

  defp cached_socket do
    %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        config_rows: [%{"configId" => "old"}, %{"configId" => "keep"}],
        config_total: 2,
        config_page_num: 3,
        config_form: %{"configId" => "old"},
        notice_rows: [%{"noticeId" => "keep"}],
        page_nums: %{"configs" => 3, "notices" => 2},
        active_modal: "config",
        profile_form: %{"nickname" => "old"},
        profile_baseline_form: %{"nickname" => "old"},
        profile_loaded: true,
        profile_dirty: true,
        password_form: %{"newPassword" => "fixture-only"}
      }
    }
  end
end
