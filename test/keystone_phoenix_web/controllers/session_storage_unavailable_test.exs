defmodule KeystonePhoenixWeb.SessionStorageUnavailableTest do
  # The test process intentionally has no SQL Sandbox connection.
  use ExUnit.Case, async: true

  import Plug.Conn

  alias KeystonePhoenix.{Auth, Identity}
  alias KeystonePhoenix.Auth.{SessionAccess, Token}
  alias KeystonePhoenixWeb.Live.Authentication
  alias KeystonePhoenixWeb.Plugs.Authenticate

  test "a session lookup failure is distinct from an invalid token" do
    user_id = Identity.v7()
    access_id = Identity.v7()

    assert {:error, :authorization_unavailable} =
             SessionAccess.check_active_access(user_id, access_id)

    refute SessionAccess.active_access?(user_id, access_id)
    assert {:error, :invalid_token} = SessionAccess.check_active_access(nil, nil)
    assert {:error, :invalid_token} = SessionAccess.check_active_access("malformed", access_id)
    refute SessionAccess.active_access?(user_id, "malformed")
    assert {:error, :invalid_token} = Auth.authenticate_access_token("invalid")

    token = signed_test_token()
    assert {:error, :authorization_unavailable} = Auth.authenticate_access_token(token)
    assert {:error, :authorization_unavailable} = Auth.session_context(token)

    response =
      Plug.Test.conn(:get, "/api/v1/users")
      |> put_req_header("authorization", "Bearer " <> token)
      |> Authenticate.call([])

    assert response.halted
    assert response.status == 503

    assert get_in(Jason.decode!(response.resp_body), ["error", "code"]) ==
             "authorization_unavailable"

    refute Map.has_key?(response.assigns, :current_user)
  end

  test "LiveView clears protected state and stops the callback on storage failure" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: %{"userId" => Identity.v7()},
        access_token: signed_test_token(),
        refresh_token: "local-test-placeholder",
        permissions: ["user:read"],
        user_rows: [%{"userId" => Identity.v7()}],
        current_uri: "/users"
      }
    }

    assert :unavailable = Authentication.step_up_status(socket, true)
    assert {:halt, rejected} = Authentication.guard_callback(socket)
    assert rejected.assigns.current_user == nil
    assert rejected.assigns.access_token == nil
    assert rejected.assigns.refresh_token == nil
    assert rejected.assigns.permissions == []
    assert rejected.assigns.user_rows == []
    assert rejected.assigns.current_uri == "/users"
    assert rejected.assigns.login_error == "认证服务暂不可用，请刷新页面后重试"
  end

  defp signed_test_token do
    user = %{user_id: Identity.v7(), username: "session_storage_test", permission_version: 1}
    {:ok, issued} = Token.issue(user, Token.access_type(), Identity.v7())
    issued.token
  end
end
