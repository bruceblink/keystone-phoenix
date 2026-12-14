defmodule KeystonePhoenix.Authz.ProfileReadStorageTest do
  # Each fault test controls only its own SQL Sandbox connection.
  use ExUnit.Case, async: true

  alias Ecto.Adapters.SQL.Sandbox
  alias KeystonePhoenix.{Identity, Repo, User}
  alias KeystonePhoenix.Authz.Principal
  alias KeystonePhoenixWeb.ProfileController
  alias KeystonePhoenixWeb.Live.AdminPages.Forms
  alias KeystonePhoenixWeb.Live.AdminSupport

  test "failed role resolution remains unavailable for HTTP and human self reads" do
    id = Identity.v7()
    actor = %{user_id: id}
    options = [authorization: %{principal: actor}]

    assert {:error, :authorization_unavailable} = User.profile(id, options)
    assert {:error, :authorization_unavailable} = User.self_profile(options)

    response = ProfileController.show(conn(actor), %{})
    assert_error(response, "authorization_unavailable")
  end

  test "self read distinguishes an ordinary user row failure from a missing account" do
    id = Identity.v7()
    actor = %Principal{subject_id: id, scope_subject_id: id}
    options = [authorization: %{principal: actor}]

    assert {:error, :service_unavailable} = User.self_profile(options)
    assert :ok = Sandbox.checkout(Repo)
    assert {:error, :not_found} = User.self_profile(options)
  end

  test "HTTP profile preserves ordinary row failure after successful role resolution" do
    assert :ok = Sandbox.checkout(Repo)
    id = Identity.v7()
    actor = %{user_id: id, data_scope: "SELF"}

    assert {:error, :not_found} = User.profile(id, authorization: %{principal: actor})

    ref = make_ref()
    handler = {__MODULE__, ref}
    event = Repo.config()[:telemetry_prefix] ++ [:query]

    assert :ok =
             :telemetry.attach(handler, event, &__MODULE__.release_connection/4, {self(), ref})

    try do
      response = ProfileController.show(conn(actor), %{})
      assert_error(response, "service_unavailable")
      assert_receive {^ref, :connection_released, :ok}
      assert_receive {^ref, :row_read_failed}
    after
      :telemetry.detach(handler)
    end
  end

  test "LiveView authorization unavailability clears old profile and password draft" do
    id = Identity.v7()

    actor = %Principal{
      subject_id: id,
      scope_subject_id: id,
      role_lookup: {:error, :authorization_unavailable}
    }

    rejected = AdminSupport.assign_profile(cached_socket(actor), true)
    assert rejected.assigns.profile_form == Forms.empty_profile_form()
    assert rejected.assigns.profile_baseline_form == Forms.empty_profile_form()
    assert rejected.assigns.password_form == Forms.empty_password_form()
    refute rejected.assigns.profile_loaded
    refute rejected.assigns.profile_dirty
  end

  test "LiveView ordinary profile read failure retains the previously loaded draft" do
    id = Identity.v7()
    actor = %Principal{subject_id: id, scope_subject_id: id}
    socket = cached_socket(actor)
    failed = AdminSupport.assign_profile(socket, true)

    assert failed.assigns.profile_form == socket.assigns.profile_form
    assert failed.assigns.profile_baseline_form == socket.assigns.profile_baseline_form
    assert failed.assigns.profile_loaded
    assert failed.assigns.profile_dirty
  end

  defp conn(actor), do: Phoenix.ConnTest.build_conn() |> Plug.Conn.assign(:current_user, actor)

  defp assert_error(response, code) do
    assert response.status == 503
    assert get_in(Jason.decode!(response.resp_body), ["error", "code"]) == code
  end

  defp cached_socket(actor) do
    %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: actor,
        permissions: [],
        profile_form: %{"nickname" => "draft"},
        profile_baseline_form: %{"nickname" => "old"},
        profile_loaded: true,
        profile_dirty: true,
        password_form: %{"newPassword" => "fixture-only"}
      }
    }
  end

  @doc false
  def release_connection(_event, _measurements, metadata, {owner, ref}) do
    if self() == owner and metadata.repo == Repo do
      case {metadata.source, metadata.result} do
        {"sys_user_role", {:ok, _rows}} ->
          send(owner, {ref, :connection_released, Sandbox.checkin(Repo)})

        {"sys_user", {:error, error}}
        when is_struct(error, DBConnection.OwnershipError) or
               is_struct(error, DBConnection.ConnectionError) ->
          send(owner, {ref, :row_read_failed})

        _ ->
          :ok
      end
    end
  end
end
