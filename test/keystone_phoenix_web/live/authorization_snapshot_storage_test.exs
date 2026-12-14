defmodule KeystonePhoenixWeb.AuthorizationSnapshotStorageTest do
  use ExUnit.Case, async: true

  alias Ecto.Adapters.SQL.Sandbox
  alias KeystonePhoenix.{Auth, Identity, Repo}
  alias KeystonePhoenix.Auth.{LoginAuthorization, Session, Token}
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.User.SysUser
  alias KeystonePhoenixWeb.Live.Authentication

  test "successful roleless reads are distinct from unavailable membership storage" do
    user = %SysUser{user_id: Identity.v7()}
    info = %{"userId" => user.user_id, "roleId" => nil}

    assert {:error, :authorization_unavailable} = LoginAuthorization.role_permissions_result(user)

    assert {:error, :authorization_unavailable} =
             LoginAuthorization.current_login_authorization_result(user)

    assert {:error, :authorization_unavailable} = Authentication.context_result(info, [])

    assert :ok = Sandbox.checkout(Repo)
    assert {:ok, {"", [], []}} = LoginAuthorization.role_permissions_result(user)

    assert {:ok, %{"permissions" => [], "userInfo" => current}} =
             LoginAuthorization.current_login_authorization_result(user)

    assert {:ok, %{role_policies: [], roles: [], permissions: []}} =
             Authentication.context_result(current, [])
  end

  test "role catalog storage failure cannot become an empty login authorization" do
    assert :ok = Sandbox.checkout(Repo)
    {user, role} = user_with_role()
    assert {:ok, {key, [key], []}} = LoginAuthorization.role_permissions_result(user)
    assert key == role.role_key

    with_failure_after("sys_user_role", 1, "sys_role", fn ->
      assert {:error, :authorization_unavailable} =
               LoginAuthorization.current_login_authorization_result(user)
    end)
  end

  test "permission catalog storage failure is retained after successful role reads" do
    assert :ok = Sandbox.checkout(Repo)
    {user, _role} = user_with_role()

    with_failure_after("sys_role", 1, "sys_role_permission", fn ->
      assert {:error, :authorization_unavailable} =
               LoginAuthorization.role_permissions_result(user)
    end)
  end

  test "protected callback stops when membership lookup fails after access validation" do
    assert :ok = Sandbox.checkout(Repo)
    socket = authenticated_socket()

    with_failure_after("sys_user", 1, "sys_user_role", fn ->
      assert_unavailable(Authentication.guard_callback(socket))
    end)
  end

  test "protected callback stops when the second role policy read fails" do
    assert :ok = Sandbox.checkout(Repo)
    socket = authenticated_socket()

    with_failure_after("sys_user_role", 2, "sys_role", fn ->
      assert_unavailable(Authentication.guard_callback(socket))
    end)
  end

  defp user_with_role do
    suffix = System.unique_integer([:positive])

    role =
      %SysRole{}
      |> SysRole.changeset(%{role_name: "Snapshot #{suffix}", role_key: "snapshot_#{suffix}"})
      |> Repo.insert!()

    user =
      %SysUser{}
      |> SysUser.create_changeset(%{
        username: "snapshot_#{suffix}",
        role_id: role.role_id,
        password: "Fixture-pass-123!"
      })
      |> Repo.insert!()

    {user, role}
  end

  defp authenticated_socket do
    {user, _role} = user_with_role()
    session_id = Session.new_session_id()
    {:ok, access} = Token.issue(user, Token.access_type(), session_id)
    {:ok, refresh} = Token.issue(user, Token.refresh_type(), session_id)

    assert :ok =
             Session.occupy(
               user.user_id,
               refresh.jti,
               access.jti,
               refresh.expires_in,
               false,
               session_id,
               "web",
               refresh.token
             )

    assert {:ok, _user} = Auth.authenticate_access_token(access.token)
    assert {:ok, current} = LoginAuthorization.current_login_authorization_result(user)
    info = current["userInfo"]
    permissions = current["permissions"]
    assert {:ok, snapshot} = Authentication.context_result(info, permissions)

    socket = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: info,
        access_token: access.token,
        refresh_token: refresh.token,
        auth_context: snapshot,
        permissions: permissions,
        user_rows: [%{"userId" => user.user_id}],
        current_uri: "/users"
      }
    }

    assert {:cont, _socket} = Authentication.guard_callback(socket)
    socket
  end

  defp assert_unavailable(result) do
    assert {:halt, rejected} = result
    assert rejected.assigns.current_user == nil
    assert rejected.assigns.access_token == nil
    assert rejected.assigns.refresh_token == nil
    assert rejected.assigns.permissions == []
    assert rejected.assigns.user_rows == []
    assert rejected.assigns.current_uri == "/users"
    assert rejected.assigns.login_error == "认证服务暂不可用，请刷新页面后重试"
  end

  defp with_failure_after(trigger, occurrence, target, check) do
    ref = make_ref()
    handler = {__MODULE__, ref}
    event = Repo.config()[:telemetry_prefix] ++ [:query]

    assert :ok =
             :telemetry.attach(
               handler,
               event,
               &__MODULE__.release_connection/4,
               {self(), ref, trigger, occurrence, target}
             )

    try do
      check.()
      assert_receive {^ref, :connection_released, :ok}
      assert_receive {^ref, :target_read_failed}
      refute_received {^ref, :query_after_failure, _}
    after
      :telemetry.detach(handler)
      Process.delete({ref, :count})
      Process.delete({ref, :failed})
    end
  end

  @doc false
  def release_connection(
        _event,
        _measurements,
        metadata,
        {owner, ref, trigger, occurrence, target}
      ) do
    if self() == owner and metadata.repo == Repo do
      if Process.get({ref, :failed}) do
        send(owner, {ref, :query_after_failure, metadata.source})
      end

      case {metadata.source, metadata.result} do
        {^trigger, {:ok, _rows}} ->
          count = Process.get({ref, :count}, 0) + 1
          Process.put({ref, :count}, count)

          if count == occurrence do
            send(owner, {ref, :connection_released, Sandbox.checkin(Repo)})
          end

        {^target, {:error, error}}
        when is_struct(error, DBConnection.OwnershipError) or
               is_struct(error, DBConnection.ConnectionError) ->
          Process.put({ref, :failed}, true)
          send(owner, {ref, :target_read_failed})

        _ ->
          :ok
      end
    end
  end
end
