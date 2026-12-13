defmodule KeystonePhoenix.Auth.PasswordHashProfileTest do
  # The full-cost regression temporarily changes one application setting.
  # ExUnit runs this synchronous case after all asynchronous cases finish.
  use KeystonePhoenix.DataCase, async: false

  import KeystonePhoenix.AdminScopeTestSupport, only: [all_scope_principal: 1]

  alias KeystonePhoenix.{Auth, User}
  alias KeystonePhoenix.User.SysUser

  @cost 12

  test "the CI flag selects only the test configuration" do
    expected = if System.get_env("KEYSTONE_CI_FAST_BCRYPT") == "1", do: 4, else: @cost
    assert Application.get_env(:bcrypt_elixir, :log_rounds, @cost) == expected

    # Neither non-test configuration imports config/test.exs, even if the
    # fast-fixture flag is present in the parent process environment.
    for env <- [:dev, :prod] do
      config = Config.Reader.read!("config/config.exs", env: env, target: :host)
      bcrypt = Keyword.get(config, :bcrypt_elixir, [])
      assert Keyword.get(bcrypt, :log_rounds, @cost) == @cost
    end
  end

  test "full-cost account creation, login and password replacement retain session semantics" do
    previous = Application.fetch_env(:bcrypt_elixir, :log_rounds)
    Application.put_env(:bcrypt_elixir, :log_rounds, @cost)

    try do
      user =
        %SysUser{}
        |> SysUser.create_changeset(%{
          username: "full_cost_#{System.unique_integer([:positive])}",
          password: "Fixture!Password123",
          status: 1
        })
        |> Repo.insert!()

      assert "$2b$12$" <> _ = user.password

      assert {:error, :invalid_credentials} =
               Auth.login_plaintext(user.username, "Incorrect!Password123")

      assert {:ok, tokens} = Auth.login_plaintext(user.username, "Fixture!Password123")
      assert {:ok, %{user_id: user_id}} = Auth.authenticate_access_token(tokens.token)
      assert user_id == user.user_id

      assert {:ok, updated} =
               User.reset_password(user.user_id, %{"password" => "Replacement!Password456"},
                 authorization: %{
                   principal: all_scope_principal(%{permissions: ["user:reset-password"]}),
                   permission: "user:reset-password"
                 }
               )

      assert "$2b$12$" <> _ = updated.password
      assert updated.password != user.password
      assert {:error, :invalid_token} = Auth.authenticate_access_token(tokens.token)

      # Stored hashes encode their own cost. A fast test configuration must
      # still verify a full-cost hash using the real application login path.
      restore_cost(previous)

      assert {:error, :invalid_credentials} =
               Auth.login_plaintext(user.username, "Fixture!Password123")

      assert {:ok, replacement} =
               Auth.login_plaintext(user.username, "Replacement!Password456")

      assert {:ok, %{user_id: ^user_id}} = Auth.authenticate_access_token(replacement.token)
    after
      restore_cost(previous)
    end
  end

  defp restore_cost({:ok, value}), do: Application.put_env(:bcrypt_elixir, :log_rounds, value)
  defp restore_cost(:error), do: Application.delete_env(:bcrypt_elixir, :log_rounds)
end
