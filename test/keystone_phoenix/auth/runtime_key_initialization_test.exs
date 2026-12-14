defmodule KeystonePhoenix.Auth.RuntimeKeyInitializationTest do
  # These cases deliberately exercise a cold, node-local runtime key cache.
  use ExUnit.Case, async: false

  alias KeystonePhoenix.Auth.Token
  alias Ecto.Adapters.SQL.Sandbox
  alias KeystonePhoenix.{Identity, Repo}

  @private_cache {Token, :private_jwk}
  @public_cache {Token, :public_jwk}
  @config_keys [:jwt_private_key, :jwt_public_key]

  setup do
    previous_config = Map.new(@config_keys, &{&1, Application.fetch_env(:keystone_phoenix, &1)})

    previous_cache =
      Map.new([@private_cache, @public_cache], &{&1, :persistent_term.get(&1, :missing)})

    on_exit(fn ->
      Enum.each(previous_config, fn
        {key, {:ok, value}} -> Application.put_env(:keystone_phoenix, key, value)
        {key, :error} -> Application.delete_env(:keystone_phoenix, key)
      end)

      Enum.each(previous_cache, fn
        {key, :missing} -> :persistent_term.erase(key)
        {key, value} -> :persistent_term.put(key, value)
      end)
    end)

    Enum.each(@config_keys, &Application.put_env(:keystone_phoenix, &1, nil))
    :persistent_term.erase(@private_cache)
    :persistent_term.erase(@public_cache)
    :ok
  end

  test "concurrent cold public key reads converge on one node-local key" do
    fingerprints = concurrently(12, fn -> fingerprint(Token.public_jwk()) end)
    assert length(Enum.uniq(fingerprints)) == 1
    assert Enum.uniq(fingerprints) == [fingerprint(Token.public_jwk())]
  end

  test "tokens issued concurrently on a cold cache all verify against the retained key" do
    user = %{user_id: Identity.v7(), username: "runtime_key_fixture", permission_version: 1}
    session_id = Identity.v7()

    issued =
      concurrently(12, fn ->
        {:ok, token} = Token.issue(user, Token.access_type(), session_id)
        token.token
      end)

    retained_key = Token.public_jwk()

    failures =
      Enum.count(issued, fn token ->
        not match?({true, _, _}, JOSE.JWT.verify_strict(retained_key, ["RS256"], token))
      end)

    assert failures == 0

    assert :ok = Sandbox.checkout(Repo)

    for token <- issued do
      assert {:ok, claims} = Token.verify(token, Token.access_type())
      assert claims["sid"] == session_id
      assert claims["sub"] == user.user_id
    end
  end

  test "configured PEM remains the authority rather than generating a fallback key" do
    fixture = JOSE.JWK.generate_key({:rsa, 2048})
    {_modules, pem} = JOSE.JWK.to_pem(fixture)
    Application.put_env(:keystone_phoenix, :jwt_private_key, pem)

    expected = fixture |> JOSE.JWK.to_public() |> fingerprint()
    fingerprints = concurrently(8, fn -> fingerprint(Token.public_jwk()) end)

    assert Enum.uniq(fingerprints) == [expected]
    assert fingerprint(Token.public_jwk()) == expected
  end

  defp fingerprint(key), do: JOSE.JWK.thumbprint(key)

  defp concurrently(count, fun) do
    parent = self()
    barrier = make_ref()

    tasks =
      for _ <- 1..count do
        Task.async(fn ->
          send(parent, {barrier, self(), :ready})

          receive do
            {^barrier, :start} -> fun.()
          after
            5_000 -> raise "runtime key test barrier timed out"
          end
        end)
      end

    try do
      Enum.each(tasks, fn task ->
        pid = task.pid
        assert_receive {^barrier, ^pid, :ready}, 5_000
      end)

      Enum.each(tasks, &send(&1.pid, {barrier, :start}))
      Task.await_many(tasks, 30_000)
    after
      Enum.each(tasks, &Task.shutdown(&1, :brutal_kill))
    end
  end
end
