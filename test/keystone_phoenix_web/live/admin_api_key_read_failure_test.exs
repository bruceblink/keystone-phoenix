defmodule KeystonePhoenixWeb.Live.AdminApiKeyReadFailureTest do
  use KeystonePhoenix.DataCase, async: false

  alias KeystonePhoenix.Auth.ApiKey
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.User.SysUser
  alias KeystonePhoenixWeb.Live.AdminEvents.ApiKeyExpiryTimer
  alias KeystonePhoenixWeb.Live.AdminEvents.Security
  alias KeystonePhoenixWeb.Live.AdminPages.ApiKeys
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback
  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure

  test "explicit read permission or scope denial clears key metadata, secret and timer" do
    owner = create_admin()
    key = issue_key(owner)

    for {scope, permissions, code} <- [
          {"ALL", [], "permission_denied"},
          {"OWNER", ["api-key:read"], "data_scope_denied"}
        ],
        {event, params} <- [
          {"refresh-api-keys", %{}},
          {"filter-api-keys", %{"query" => "new", "status" => "active"}},
          {"paginate-api-keys", %{"page" => "3"}}
        ] do
      socket = cached_socket(owner, key, scope, permissions)
      timer = socket.assigns.api_key_expiry_timer

      assert {:noreply, rejected} = Security.handle_event(event, params, socket)
      assert_cleared(rejected, code)
      assert Process.read_timer(timer) == false
    end
  end

  test "authorized retry restores only current owner metadata, not the old plaintext" do
    owner = create_admin()
    other = create_admin()
    key = issue_key(owner)
    _foreign = issue_key(other)
    socket = cached_socket(owner, key, "ALL", [])

    assert {:noreply, rejected} = Security.handle_event("refresh-api-keys", %{}, socket)
    assert_cleared(rejected, "permission_denied")

    authorized = Phoenix.Component.assign(rejected, permissions: ["api-key:read"])
    assert {:noreply, restored} = Security.handle_event("refresh-api-keys", %{}, authorized)
    assert restored.assigns.api_key_total == 1
    assert [%{id: id} = metadata] = restored.assigns.api_key_rows
    assert id == key.id
    refute Map.has_key?(metadata, :api_key)
    refute Map.has_key?(metadata, :key_hash)
    assert restored.assigns.issued_api_key == nil
    assert restored.assigns.api_key_feedback == nil
    assert restored.assigns.page_nums["api-keys"] == 1
    assert is_reference(restored.assigns.api_key_expiry_timer)
    ApiKeyExpiryTimer.cancel(restored)
  end

  test "expiry refresh denial clears state and ignores a repeated or nil timer token" do
    owner = create_admin()
    key = issue_key(owner)
    socket = cached_socket(owner, key, "ALL", [])
    timer = socket.assigns.api_key_expiry_timer
    token = socket.assigns.api_key_expiry_token
    Process.cancel_timer(timer)

    expired = Map.put(key, :expires_at, DateTime.add(DateTime.utc_now(), -1, :second))
    socket = Phoenix.Component.assign(socket, api_key_rows: [expired], api_key_status: "active")

    assert {:noreply, rejected} = Security.handle_info({:api_key_expiry_tick, token}, socket)
    assert_cleared(rejected, "permission_denied")

    assert {:noreply, ^rejected} = Security.handle_info({:api_key_expiry_tick, token}, rejected)
    assert {:noreply, ^rejected} = Security.handle_info({:api_key_expiry_tick, nil}, rejected)
  end

  test "ordinary service failure retains cached rows and unavailable authorization clears them" do
    owner = create_admin()
    key = issue_key(owner)
    socket = cached_socket(owner, key, "ALL", ["api-key:read"])
    timer = socket.assigns.api_key_expiry_timer

    failed =
      ReadFailure.handle(socket, :api_key_rows, :api_key_feedback, :service_unavailable, "读取失败")

    assert failed.assigns.api_key_rows == socket.assigns.api_key_rows
    assert failed.assigns.page_nums == socket.assigns.page_nums
    assert failed.assigns.api_key_expiry_timer == timer
    assert failed.assigns.issued_api_key == socket.assigns.issued_api_key

    rejected =
      ReadFailure.handle(
        socket,
        :api_key_rows,
        :api_key_feedback,
        :authorization_unavailable,
        "读取失败"
      )

    assert_cleared(rejected, "service_unavailable")
    assert Process.read_timer(timer) == false
  end

  defp assert_cleared(socket, code) do
    assert socket.assigns.api_key_rows == []
    assert socket.assigns.api_key_total == 0
    assert socket.assigns.api_key_form == ApiKeys.empty_form()
    assert socket.assigns.api_key_scope_query == ""
    assert socket.assigns.issued_api_key == nil
    assert socket.assigns.api_key_expiry_timer == nil
    assert socket.assigns.api_key_expiry_token == nil
    assert socket.assigns.active_modal == nil
    assert socket.assigns.api_key_query == "fixture"
    assert socket.assigns.page_nums == %{"api-keys" => 1, "configs" => 3}
    assert socket.assigns.config_rows == [%{"configId" => "keep"}]
    assert Feedback.code(socket.assigns.api_key_feedback) == code
  end

  defp create_admin do
    role = Repo.get_by!(SysRole, role_key: "admin", deleted: false)

    %SysUser{}
    |> SysUser.create_changeset(%{
      "username" => "key_read_#{System.unique_integer([:positive])}",
      "password" => "Strong!123",
      "role_id" => role.role_id,
      "status" => 1
    })
    |> Repo.insert!()
  end

  defp issue_key(owner) do
    expiry = DateTime.add(DateTime.utc_now(), 600, :second)
    assert {:ok, issued} = ApiKey.issue(owner.user_id, "fixture key", ["api-key:read"], expiry)
    assert [key] = ApiKey.list(owner.user_id)
    assert key.id == issued.id
    key
  end

  defp cached_socket(owner, key, scope, permissions) do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: %{user_id: owner.user_id, data_scope: scope},
        permissions: permissions,
        active_panel: "api-keys",
        active_modal: "api-key",
        api_key_rows: [key],
        api_key_total: 1,
        api_key_query: "fixture",
        api_key_status: "all",
        api_key_scope_query: "fixture scope",
        api_key_form: %{"name" => "old draft"},
        api_key_now: DateTime.utc_now(),
        api_key_expiry_timer: nil,
        api_key_expiry_token: nil,
        issued_api_key: %{api_key: "fixture-only-secret"},
        config_rows: [%{"configId" => "keep"}],
        page_nums: %{"api-keys" => 2, "configs" => 3},
        page_sizes: %{"api-keys" => 20}
      }
    }

    ApiKeyExpiryTimer.schedule(socket, key.expires_at)
  end
end
