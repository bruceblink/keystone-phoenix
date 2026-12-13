defmodule KeystonePhoenix.Authz.RoleAccessUnavailableTest do
  use ExUnit.Case, async: true

  import Plug.Conn

  alias KeystonePhoenix.{Identity, Menu}
  alias KeystonePhoenix.Auth.ApiKey
  alias KeystonePhoenix.Authz.Principal
  alias KeystonePhoenix.User.RoleResolution
  alias KeystonePhoenixWeb.Plugs.ApiKeyAuthenticate

  test "empty role sets and unavailable role sets remain distinguishable" do
    assert {:ok, []} = Menu.permissions_for_user_result(%{role_id: nil})
    assert {:ok, []} = Menu.menus_for_user_result(%{role_id: nil})

    actor = %{user_id: Identity.v7(), role_id: Identity.v7()}
    subject = Principal.from_user(actor)

    refute Principal.roles_available?(subject)

    for candidate <- [actor, subject] do
      assert {:error, :authorization_unavailable} = Menu.permissions_for_user_result(candidate)
      assert {:error, :authorization_unavailable} = Menu.menus_for_user_result(candidate)

      assert_raise RoleResolution.UnavailableError, fn ->
        Menu.permissions_for_user(candidate)
      end

      assert_raise RoleResolution.UnavailableError, fn ->
        Menu.menus_for_user(candidate)
      end
    end
  end

  test "a failed normalized principal never resolves from retained role IDs" do
    actor = %Principal{
      roles: [Identity.v7()],
      role_lookup: {:error, :authorization_unavailable}
    }

    assert {:error, :authorization_unavailable} = RoleResolution.resolve(actor)
    assert {:error, :authorization_unavailable} = Menu.permissions_for_user_result(actor)
    assert {:error, :authorization_unavailable} = Menu.menus_for_user_result(actor)
  end

  test "API key operations report database connection unavailability rather than denial" do
    user_id = Identity.v7()

    assert {:error, :authorization_unavailable} =
             ApiKey.issue(user_id, "test worker", ["user:read"])

    assert {:error, :authorization_unavailable} = ApiKey.rotate(user_id, Identity.v7())

    # Only a syntactically valid local test fixture; this is not a usable credential.
    fixture = "ks_live_" <> String.duplicate("a", 10) <> "_" <> String.duplicate("b", 43)
    assert {:error, :authorization_unavailable} = ApiKey.authenticate(fixture)

    response =
      Plug.Test.conn(:get, "/api/v1/users")
      |> put_req_header("authorization", "ApiKey " <> fixture)
      |> ApiKeyAuthenticate.call([])

    assert response.halted
    assert response.status == 503

    assert get_in(Jason.decode!(response.resp_body), ["error", "code"]) ==
             "authorization_unavailable"

    refute Map.has_key?(response.assigns, :api_key_principal)
  end
end
