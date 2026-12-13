defmodule KeystonePhoenix.Auth.Passkey.CeremonyTest do
  # All key material is generated inside the isolated test database.
  use KeystonePhoenixWeb.ConnCase, async: false

  alias KeystonePhoenix.Auth.Passkey.{Accounts, Ceremony, Challenge, Credential, Credentials}
  alias KeystonePhoenix.{Auth, Identity, Repo}
  alias KeystonePhoenix.User.SysUser

  @rp "localhost"
  @origin "http://localhost:4000"
  @opts [user_verification: "required", seconds: 120]

  test "new registration uses Wax and retains the legacy database representation" do
    account = account()
    {public_key, _private_key} = test_key()
    id = :crypto.strong_rand_bytes(32)
    challenge = registration_challenge()

    options = Ceremony.registration_options(challenge, account, rp_name: "Test RP")
    assert options.user.id == url64(account.id)
    assert options.authenticatorSelection.residentKey == "required"
    assert options.authenticatorSelection.userVerification == "required"
    assert options.excludeCredentials == []

    assert {:ok, _id} = Challenge.issue(challenge)
    assert :ok = Challenge.consume(Ceremony.retain_challenge(challenge))

    credential = registration_fixture(challenge, id, public_key)
    assert {:ok, attrs} = Ceremony.verify_registration(credential, challenge)
    assert attrs.key_id == id
    assert :erlang.binary_to_term(attrs.public_key, [:safe]) == public_key

    assert {:ok, stored} = Credentials.add(account, attrs, " Test credential ")
    assert stored.user_id == account.id
    assert stored.label == "Test credential"

    options = Ceremony.registration_options(registration_challenge(), account, rp_name: "Test RP")
    assert options.excludeCredentials == [%{type: "public-key", id: url64(id)}]

    other = account()
    assert {:error, :invalid_credential} = Credentials.add(other, attrs, "duplicate")
    assert Repo.get_by!(Credential, key_id: id).user_id == account.id
    assert {:error, :passkey_challenge_invalid} = Challenge.consume(challenge)
  end

  test "an existing credential can authenticate without rewriting its public key" do
    account = account()
    {public_key, private_key} = test_key()
    id = :crypto.strong_rand_bytes(32)
    serialized = :erlang.term_to_binary(public_key)

    # Directly insert the deployed representation, not the new registration path.
    key =
      Repo.insert!(%Credential{
        user_id: account.id,
        key_id: id,
        public_key: serialized,
        label: "Legacy fixture"
      })

    assert {:ok, challenge} = Ceremony.authentication_challenge(@rp, @origin, @opts)
    options = Ceremony.authentication_options(challenge)
    assert options.allowCredentials == []
    assert options.rpId == @rp
    assert options.userVerification == "required"

    assert {:ok, _} = Challenge.issue(challenge)
    retained = Ceremony.retain_challenge(challenge)
    assert :ok = Challenge.consume(retained)
    credential = assertion_fixture(challenge, id, private_key, account.id)

    assert {:ok, restored} = Ceremony.restore_challenge(retained, config())
    assert restored.bytes == challenge.bytes
    assert restored.issued_at == challenge.issued_at
    assert {:ok, authenticated} = Ceremony.verify_authentication(credential, restored)
    assert authenticated.id == account.id
    assert authenticated.user_id == account.user_id

    updated = Repo.get!(Credential, key.id)
    assert updated.public_key == serialized
    assert updated.updated_at == key.updated_at
    assert updated.last_used_at != nil
    assert {:error, :passkey_challenge_invalid} = Challenge.consume(retained)
  end

  test "rejects wrong origin, challenge, user verification and discoverability" do
    {public_key, _private_key} = test_key()
    id = :crypto.strong_rand_bytes(32)
    challenge = registration_challenge()

    for credential <- [
          registration_fixture(challenge, id, public_key, origin: "https://example.invalid"),
          registration_fixture(registration_challenge(), id, public_key),
          registration_fixture(challenge, id, public_key, flags: 0x41),
          put_in(
            registration_fixture(challenge, id, public_key),
            ["clientExtensionResults", "credProps", "rk"],
            false
          ),
          Map.put(
            registration_fixture(challenge, id, public_key),
            "id",
            url64(:crypto.strong_rand_bytes(32))
          )
        ] do
      assert {:error, :invalid_credential} = Ceremony.verify_registration(credential, challenge)
    end

    assert {:error, :passkey_challenge_invalid} =
             Ceremony.restore_challenge(Ceremony.retain_challenge(challenge), %{
               config()
               | origin: "https://example.invalid"
             })
  end

  test "assertion failure never changes the stored credential or its owner" do
    account = account()
    {public_key, private_key} = test_key()
    id = :crypto.strong_rand_bytes(32)

    assert {:ok, key} =
             Credentials.add(
               account,
               %{key_id: id, public_key: :erlang.term_to_binary(public_key)},
               nil
             )

    assert {:ok, challenge} = Ceremony.authentication_challenge(@rp, @origin, @opts)
    credential = assertion_fixture(challenge, id, private_key, account.id)

    for invalid <- [
          put_in(credential, ["response", "userHandle"], url64(Identity.v7())),
          put_in(credential, ["response", "signature"], url64(<<0, 1, 2>>)),
          assertion_fixture(challenge, id, private_key, account.id,
            origin: "https://example.invalid"
          ),
          assertion_fixture(challenge, id, private_key, account.id, flags: 1)
        ] do
      assert {:error, :invalid_credential} = Ceremony.verify_authentication(invalid, challenge)
    end

    assert Repo.get!(Credential, key.id).last_used_at == nil

    Repo.delete!(key)
    assert {:error, :invalid_credential} = Ceremony.verify_authentication(credential, challenge)
  end

  test "account mapping returns the persisted handle on repeated registration" do
    user = user()
    assert {:ok, first} = Accounts.for_user(user)
    assert {:ok, second} = Accounts.for_user(user)
    assert first.id == second.id
    assert {:ok, %{user_id: user_id}} = Accounts.local_user(second)
    assert user_id == user.user_id
  end

  @tag :integration
  test "HTTP registration and login use the unchanged browser contract", %{conn: conn} do
    previous = Application.get_env(:keystone_phoenix, :passkey)

    Application.put_env(
      :keystone_phoenix,
      :passkey,
      Map.merge(config(), %{enabled: true, rp_name: "Test RP"})
    )

    on_exit(fn -> Application.put_env(:keystone_phoenix, :passkey, previous) end)

    user = user()
    assert {:ok, tokens} = Auth.login_plaintext(user.username, "Fixture!Password123", true)

    conn =
      conn
      |> put_req_header("accept", "application/json")
      |> put_req_header("authorization", "Bearer " <> tokens.token)
      |> get("/api/v1/auth/webauthn/register/options")

    assert %{"data" => %{"challengeId" => challenge_id, "options" => options}} =
             json_response(conn, 200)

    pending = get_session(conn, :keystone_passkey_registration)
    assert {:ok, challenge} = Ceremony.restore_challenge(pending["challenge"], config())
    {public_key, private_key} = test_key()
    id = :crypto.strong_rand_bytes(32)

    response =
      conn
      |> recycle()
      |> put_req_header("accept", "application/json")
      |> put_req_header("authorization", "Bearer " <> tokens.token)
      |> post("/api/v1/auth/webauthn/register", %{
        "challengeId" => challenge_id,
        "credential" => registration_fixture(challenge, id, public_key),
        "label" => "HTTP fixture"
      })

    assert %{"data" => %{"registered" => true}} = json_response(response, 200)
    assert {:ok, account} = Accounts.for_user(user)
    assert options["user"]["id"] == url64(account.id)

    assert :ok = Auth.logout(tokens.refresh_token)

    login =
      build_conn()
      |> put_req_header("accept", "application/json")
      |> get("/api/v1/auth/webauthn/login/options")

    assert %{"data" => %{"challengeId" => login_id}} = json_response(login, 200)
    retained = get_session(login, :keystone_passkey_authentication)["challenge"]
    assert {:ok, assertion_challenge} = Ceremony.restore_challenge(retained, config())

    login_response =
      login
      |> recycle()
      |> put_req_header("accept", "application/json")
      |> post("/api/v1/auth/webauthn/login", %{
        "challengeId" => login_id,
        "credential" => assertion_fixture(assertion_challenge, id, private_key, account.id)
      })

    assert %{"data" => %{"authenticationLevel" => "AAL2", "accessToken" => access_token}} =
             json_response(login_response, 200)

    assert {:ok, authenticated} = Auth.authenticate_access_token(access_token)
    assert authenticated.user_id == user.user_id

    assert {:ok, claims} = Auth.Token.verify(access_token, Auth.Token.access_type())
    assert claims["aal"] == "AAL2"
    assert claims["amr"] == ["webauthn"]

    # Reuse the original signed session and assertion; the database challenge
    # is already gone, so this second request must not issue another session.
    replay =
      login
      |> recycle()
      |> put_req_header("accept", "application/json")
      |> post("/api/v1/auth/webauthn/login", %{
        "challengeId" => login_id,
        "credential" => assertion_fixture(assertion_challenge, id, private_key, account.id)
      })

    assert %{"error" => %{"code" => "invalid_credential"}} = json_response(replay, 401)
  end

  defp user do
    %SysUser{}
    |> SysUser.create_changeset(%{
      username: "pk_#{System.unique_integer([:positive])}",
      password: "Fixture!Password123",
      status: 1
    })
    |> Repo.insert!()
  end

  defp account do
    {:ok, account} = Accounts.for_user(user())
    account
  end

  defp config do
    %{rp_id: @rp, origin: @origin, user_verification: "required", challenge_ttl_seconds: 120}
  end

  defp registration_challenge, do: Ceremony.registration_challenge(@rp, @origin, @opts)

  defp test_key do
    {<<4, x::binary-size(32), y::binary-size(32)>>, private_key} =
      :crypto.generate_key(:ecdh, :secp256r1)

    {%{1 => 2, 3 => -7, -1 => 1, -2 => x, -3 => y}, private_key}
  end

  defp registration_fixture(challenge, id, key, opts \\ []) do
    cose = key |> Map.update!(-2, &bytes/1) |> Map.update!(-3, &bytes/1) |> CBOR.encode()
    flags = Keyword.get(opts, :flags, 0x45)

    auth_data =
      :crypto.hash(:sha256, @rp) <>
        <<flags, 0::32, 0::128, byte_size(id)::16>> <> id <> cose

    object = CBOR.encode(%{"fmt" => "none", "attStmt" => %{}, "authData" => bytes(auth_data)})

    %{
      "id" => url64(id),
      "type" => "public-key",
      "clientExtensionResults" => %{"credProps" => %{"rk" => true}},
      "response" => %{
        "attestationObject" => url64(object),
        "clientDataJSON" => url64(client_data(challenge, "webauthn.create", opts))
      }
    }
  end

  defp assertion_fixture(challenge, id, private_key, handle, opts \\ []) do
    flags = Keyword.get(opts, :flags, 5)
    data = :crypto.hash(:sha256, @rp) <> <<flags, 1::32>>
    client = client_data(challenge, "webauthn.get", opts)

    signature =
      :crypto.sign(:ecdsa, :sha256, data <> :crypto.hash(:sha256, client), [
        private_key,
        :secp256r1
      ])

    %{
      "id" => url64(id),
      "type" => "public-key",
      "response" => %{
        "authenticatorData" => url64(data),
        "clientDataJSON" => url64(client),
        "signature" => url64(signature),
        "userHandle" => url64(handle)
      }
    }
  end

  defp client_data(challenge, type, opts) do
    Jason.encode!(%{
      "type" => type,
      "challenge" => url64(challenge.bytes),
      "origin" => Keyword.get(opts, :origin, @origin),
      "crossOrigin" => false
    })
  end

  defp bytes(value), do: %CBOR.Tag{tag: :bytes, value: value}
  defp url64(value), do: Base.url_encode64(value, padding: false)
end
