defmodule KeystonePhoenix.Auth.LoginProjectionStorageTest do
  # Login and restore use the shared runtime JWT key cache and registry.
  use ExUnit.Case, async: false

  import Ecto.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias KeystonePhoenix.{Auth, Identity, Repo}
  alias KeystonePhoenix.Auth.{AuthSession, BrowserSession, RefreshToken, Session}
  alias KeystonePhoenix.Post.SysPost
  alias KeystonePhoenix.User.SysUser
  alias KeystonePhoenixWeb.Live.LoginEvents
  alias KeystonePhoenixWeb.LiveViewSessionController

  @password "Fixture-pass-123!"

  test "login projection distinguishes unavailable policy storage from a normal empty role set" do
    user = %SysUser{user_id: Identity.v7()}
    assert {:error, :authorization_unavailable} = Auth.current_login_user_result(user)

    assert :ok = Sandbox.checkout(Repo)

    assert {:ok, %{"roles" => [], "permissions" => [], "userInfo" => info}} =
             Auth.current_login_user_result(user)

    assert info["userId"] == user.user_id
  end

  test "an unavailable display relation is not a successful login projection" do
    assert :ok = Sandbox.checkout(Repo)
    user = create_user()
    assert {:ok, %{"userInfo" => %{"postName" => name}}} = Auth.current_login_user_result(user)
    assert name != ""

    with_unavailable_post(fn ->
      assert {:error, :service_unavailable} = Auth.current_login_user_result(user)
    end)
  end

  test "late audit actor scope failure cannot become an empty display name" do
    assert :ok = Sandbox.checkout(Repo)
    actor = create_user(false)

    user =
      create_user(false) |> Ecto.Changeset.change(creator_id: actor.user_id) |> Repo.update!()

    assert {:ok, %{"userInfo" => %{"creatorName" => ""}}} =
             Auth.current_login_user_result(user)

    ref = make_ref()
    handler = {__MODULE__, ref}

    assert :ok =
             :telemetry.attach(
               handler,
               Repo.config()[:telemetry_prefix] ++ [:query],
               &__MODULE__.release_after_projection/4,
               {self(), ref}
             )

    try do
      assert {:error, :authorization_unavailable} = Auth.current_login_user_result(user)
      assert_receive {^ref, :released, :ok}
      assert_receive {^ref, :snapshot_failed}
      refute_received {^ref, :query_after_failure, _}
    after
      :telemetry.detach(handler)
      Process.delete({ref, :count})
      Process.delete({ref, :failed})
    end
  end

  test "passkey session creation does not occupy a session if the projection fails" do
    assert :ok = Sandbox.checkout(Repo)
    user = create_user()

    with_unavailable_post(fn ->
      assert {:error, :unavailable} = Auth.login_passkey_user(user.user_id)
    end)

    refute Repo.exists?(from s in AuthSession, where: s.user_id == ^user.user_id)
    refute Repo.exists?(from t in RefreshToken, where: t.user_id == ^user.user_id)
  end

  test "failed forced password login preserves the existing session" do
    assert :ok = Sandbox.checkout(Repo)
    user = create_user()
    assert {:ok, tokens} = Auth.login_plaintext(user.username, @password)

    with_unavailable_post(fn ->
      assert {:error, :unavailable} = Auth.login_plaintext(user.username, @password, true)
    end)

    assert Session.active?(user.user_id, tokens.refresh_jti)
    assert {:ok, _user} = Auth.authenticate_access_token(tokens.token)
    assert 1 == Repo.aggregate(from(s in AuthSession, where: s.user_id == ^user.user_id), :count)
    assert 1 == Repo.aggregate(from(t in RefreshToken, where: t.user_id == ^user.user_id), :count)
  end

  test "failed refresh projection leaves the original refresh token usable" do
    assert :ok = Sandbox.checkout(Repo)
    user = create_user()
    assert {:ok, tokens} = Auth.login_plaintext(user.username, @password)

    with_unavailable_post(fn ->
      assert {:error, :unavailable} = Auth.refresh(tokens.refresh_token)
    end)

    assert Session.active?(user.user_id, tokens.refresh_jti)
    assert 1 == Repo.aggregate(from(t in RefreshToken, where: t.user_id == ^user.user_id), :count)
    assert {:ok, rotated} = Auth.refresh(tokens.refresh_token)
    assert rotated.refresh_jti != tokens.refresh_jti
  end

  test "browser restoration clears local state but does not revoke the shared session" do
    assert :ok = Sandbox.checkout(Repo)
    user = create_user()
    assert {:ok, tokens} = Auth.login_plaintext(user.username, @password)
    assert {:ok, %{user: restored}} = BrowserSession.restore(tokens.refresh_token)
    assert restored.user_id == user.user_id

    with_unavailable_post(fn ->
      assert {:ok, rejected} =
               LoginEvents.restore_from_session(initial_socket(), session(tokens))

      assert_unavailable(rejected)
    end)

    assert Session.active?(user.user_id, tokens.refresh_jti)
    assert {:ok, _user} = Auth.authenticate_access_token(tokens.token)
  end

  test "initial authorization snapshot failure stops before dashboard initialization" do
    assert :ok = Sandbox.checkout(Repo)
    user = create_user(false)
    assert {:ok, tokens} = Auth.login_plaintext(user.username, @password)
    assert {:ok, %{user: restored}} = BrowserSession.restore(tokens.refresh_token)
    assert restored.user_id == user.user_id

    ref = make_ref()
    handler = {__MODULE__, ref}

    assert :ok =
             :telemetry.attach(
               handler,
               Repo.config()[:telemetry_prefix] ++ [:query],
               &__MODULE__.release_after_projection/4,
               {self(), ref}
             )

    try do
      assert {:ok, rejected} =
               LoginEvents.restore_from_session(initial_socket(), session(tokens))

      assert_unavailable(rejected)
      assert_receive {^ref, :released, :ok}
      assert_receive {^ref, :snapshot_failed}
      refute_received {^ref, :query_after_failure, _}
    after
      :telemetry.detach(handler)
      Process.delete({ref, :count})
      Process.delete({ref, :failed})
    end
  end

  defp create_user(with_post \\ true) do
    suffix = System.unique_integer([:positive])

    post_id =
      if with_post do
        %SysPost{}
        |> SysPost.changeset(%{
          post_name: "Projection #{suffix}",
          post_code: "projection_#{suffix}"
        })
        |> Repo.insert!()
        |> Map.fetch!(:post_id)
      end

    %SysUser{}
    |> SysUser.create_changeset(%{
      username: "projection_#{suffix}",
      password: @password,
      post_id: post_id,
      status: 1
    })
    |> Repo.insert!()
  end

  # A connection-local temporary relation shadows only the display table.
  # The production relation, schema, permissions and other test connections are untouched.
  defp with_unavailable_post(check) do
    Repo.query!("CREATE TEMP TABLE sys_post (fixture_only integer) ON COMMIT DROP")
    Repo.query!("SET LOCAL search_path TO pg_temp, public")

    try do
      check.()
    after
      Repo.query!("DROP TABLE pg_temp.sys_post")
      Repo.query!("SET LOCAL search_path TO public")
    end
  end

  defp initial_socket do
    %Phoenix.LiveView.Socket{
      transport_pid: self(),
      assigns: %{
        __changed__: %{},
        current_user: nil,
        restoring_session: true,
        current_uri: "/users"
      }
    }
  end

  defp session(tokens), do: %{LiveViewSessionController.session_key() => tokens.refresh_token}

  defp assert_unavailable(socket) do
    assert socket.assigns.current_user == nil
    assert socket.assigns.access_token == nil
    assert socket.assigns.refresh_token == nil
    assert socket.assigns.auth_context == nil
    assert socket.assigns.user_rows == []
    assert socket.assigns.permissions == []
    assert socket.assigns.current_uri == "/users"
    refute socket.assigns.restoring_session
    assert socket.assigns.login_error == "认证服务暂不可用，请刷新页面后重试"
  end

  @doc false
  def release_after_projection(_event, _measurements, metadata, {owner, ref}) do
    if self() == owner and metadata.repo == Repo do
      if Process.get({ref, :failed}) do
        send(owner, {ref, :query_after_failure, metadata.source})
      end

      case {metadata.source, metadata.result} do
        {"sys_user_role", {:ok, _}} ->
          count = Process.get({ref, :count}, 0) + 1
          Process.put({ref, :count}, count)

          if count == 3 do
            send(owner, {ref, :released, Sandbox.checkin(Repo)})
          end

        {"sys_user_role", {:error, error}}
        when is_struct(error, DBConnection.OwnershipError) or
               is_struct(error, DBConnection.ConnectionError) ->
          Process.put({ref, :failed}, true)
          send(owner, {ref, :snapshot_failed})

        _ ->
          :ok
      end
    end
  end
end
