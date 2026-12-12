defmodule KeystonePhoenixWeb.UserProfileAuthorizationTest do
  use KeystonePhoenix.DataCase, async: false

  import KeystonePhoenixWeb.LiveAuthenticationTestSupport, only: [create_scoped_user: 0]

  alias KeystonePhoenix.User

  test "profile reads require a principal and remain inside the self boundary" do
    {actor, _role} = create_scoped_user()
    {other, _other_role} = create_scoped_user()

    assert {:error, :authorization_required} = User.profile(actor.user_id)

    options = [authorization: %{principal: actor}]

    assert {:ok, %{"user" => %{"userId" => user_id}}} = User.profile(actor.user_id, options)
    assert user_id == actor.user_id

    assert {:error, :data_scope_denied} = User.profile(other.user_id, options)
  end

  test "profile read rejects missing and malformed authorization options" do
    {actor, _role} = create_scoped_user()

    assert {:error, :authorization_required} = User.profile(actor.user_id, [])
    assert {:error, :authorization_required} = User.profile(actor.user_id, authorization: %{})
  end
end
