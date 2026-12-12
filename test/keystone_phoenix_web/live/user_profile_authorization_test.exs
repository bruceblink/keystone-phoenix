defmodule KeystonePhoenixWeb.UserProfileAuthorizationTest do
  use KeystonePhoenix.DataCase, async: false

  import KeystonePhoenixWeb.LiveAuthenticationTestSupport,
    only: [create_scoped_user: 0, create_user: 1]

  alias KeystonePhoenix.Auth
  alias KeystonePhoenix.Repo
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

  test "profile resource scope must allow the authenticated principal" do
    {actor, role} = create_scoped_user()
    Repo.update!(Ecto.Changeset.change(role, data_scope: "DEPARTMENT"))

    assert {:error, :data_scope_denied} =
             User.profile(actor.user_id, authorization: %{principal: actor})
  end

  test "a roleless human session reads only its own account without expanding management scope" do
    {:ok, actor} = create_user(%{})
    {:ok, other} = create_user(%{})
    actor = Repo.update!(Ecto.Changeset.change(actor, creator_id: other.user_id))
    options = [authorization: %{principal: actor}]

    assert {:ok, %{"user" => profile}} = User.self_profile(options)
    assert profile["userId"] == actor.user_id
    assert profile["creatorName"] == ""
    assert Auth.current_login_user(actor)["userInfo"]["creatorName"] == ""

    assert {:error, :data_scope_denied} = User.profile(actor.user_id, options)
    assert {:error, :data_scope_denied} = User.profile(other.user_id, options)
    assert {:error, :authorization_required} = User.self_profile([])
  end

  test "service credentials cannot read the human session profile" do
    {actor, _role} = create_scoped_user()

    principal = %{
      user_id: actor.user_id,
      credential_type: "API_KEY",
      data_scope: "ALL"
    }

    assert {:error, :permission_denied} =
             User.self_profile(authorization: %{principal: principal})

    assert {:error, :permission_denied} =
             User.profile(actor.user_id, authorization: %{principal: principal})
  end

  test "profile read rejects missing and malformed authorization options" do
    {actor, _role} = create_scoped_user()

    assert {:error, :authorization_required} = User.profile(actor.user_id, [])
    assert {:error, :authorization_required} = User.profile(actor.user_id, authorization: %{})
  end
end
