defmodule KeystonePhoenix.Auth.Passkey.Ceremony do
  @moduledoc """
  Application transport and storage adapter for Wax WebAuthn verification.

  Wax performs registration and assertion cryptography. The adapter retains the
  previous discoverable-credential options, UUID handle and stored COSE format.
  """

  alias KeystonePhoenix.Auth.Passkey.{Account, Credential, Credentials}

  def registration_challenge(rp_id, origin, opts) do
    Wax.new_registration_challenge(
      rp_id: rp_id,
      origin: origin,
      user_verification: Keyword.fetch!(opts, :user_verification),
      timeout: Keyword.fetch!(opts, :seconds),
      attestation: "none",
      trusted_attestation_types: [:none],
      verify_trust_root: false
    )
  end

  def authentication_challenge(rp_id, origin, opts) do
    if Credentials.any?() do
      {:ok, new_authentication_challenge(rp_id, origin, opts)}
    else
      {:error, :no_credentials}
    end
  end

  defp new_authentication_challenge(rp_id, origin, opts) do
    Wax.new_authentication_challenge(
      rp_id: rp_id,
      origin: origin,
      user_verification: Keyword.fetch!(opts, :user_verification),
      timeout: Keyword.fetch!(opts, :seconds),
      silent_authentication_enabled: false
    )
  end

  def retain_challenge(%Wax.Challenge{} = challenge),
    do: Map.take(challenge, [:type, :bytes, :issued_at, :rp_id, :origin])

  @doc "Restore an issued challenge only under the current trusted relying-party configuration."
  def restore_challenge(
        %{type: type, bytes: bytes, issued_at: issued, rp_id: rp_id, origin: origin},
        config
      )
      when type in [:attestation, :authentication] and is_binary(bytes) and
             byte_size(bytes) == 32 and is_integer(issued) do
    if rp_id == config[:rp_id] and origin == config[:origin] and
         issued <= System.system_time(:second) do
      opts = [
        user_verification: config[:user_verification],
        seconds: config[:challenge_ttl_seconds]
      ]

      challenge =
        case type do
          :attestation -> registration_challenge(rp_id, origin, opts)
          :authentication -> new_authentication_challenge(rp_id, origin, opts)
        end

      {:ok, %{challenge | bytes: bytes, issued_at: issued}}
    else
      {:error, :passkey_challenge_invalid}
    end
  end

  def restore_challenge(_retained, _config), do: {:error, :passkey_challenge_invalid}

  def registration_options(challenge, %Account{} = account, opts) do
    %{
      challenge: url64(challenge.bytes),
      rp: %{id: challenge.rp_id, name: Keyword.fetch!(opts, :rp_name)},
      user: %{id: url64(account.id), name: account.username, displayName: account.username},
      pubKeyCredParams: [%{type: "public-key", alg: -7}, %{type: "public-key", alg: -257}],
      authenticatorSelection: %{
        residentKey: "required",
        requireResidentKey: true,
        userVerification: challenge.user_verification
      },
      extensions: %{credProps: true},
      excludeCredentials:
        Enum.map(Credentials.ids(account), &%{type: "public-key", id: url64(&1)}),
      attestation: challenge.attestation,
      timeout: challenge.timeout * 1000
    }
  end

  def authentication_options(challenge) do
    %{
      challenge: url64(challenge.bytes),
      rpId: challenge.rp_id,
      allowCredentials: [],
      userVerification: challenge.user_verification,
      timeout: challenge.timeout * 1000
    }
  end

  def verify_registration(
        %{"response" => %{"attestationObject" => object, "clientDataJSON" => client_data}} =
          credential,
        %Wax.Challenge{type: :attestation} = challenge
      ) do
    with true <- discoverable?(credential),
         {:ok, object} <- decode(object),
         {:ok, client_data} <- decode(client_data),
         {:ok, {%{attested_credential_data: attested}, _result}} <-
           Wax.register(object, client_data, challenge),
         %Wax.AttestedCredentialData{credential_id: key_id, credential_public_key: cose} <-
           attested,
         true <- Credential.valid_key_id?(key_id) and is_map(cose),
         true <- registration_id_matches?(credential, key_id) do
      {:ok, %{key_id: key_id, public_key: :erlang.term_to_binary(cose)}}
    else
      _ -> {:error, :invalid_credential}
    end
  rescue
    _error -> {:error, :invalid_credential}
  end

  def verify_registration(_credential, _challenge), do: {:error, :invalid_credential}

  def verify_authentication(
        %{
          "id" => id,
          "response" =>
            %{
              "authenticatorData" => auth_data,
              "clientDataJSON" => client_data,
              "signature" => sig
            } =
              response
        },
        %Wax.Challenge{type: :authentication} = challenge
      ) do
    with {:ok, id} <- decode(id),
         {:ok, auth_data} <- decode(auth_data),
         {:ok, client_data} <- decode(client_data),
         {:ok, sig} <- decode(sig),
         {:ok, key} <- Credentials.fetch(id),
         true <- handle_matches?(response, key.user_id),
         {:ok, cose} <- stored_key(key.public_key),
         {:ok, _auth_data} <-
           Wax.authenticate(id, auth_data, sig, client_data, challenge, [{id, cose}]) do
      Credentials.touch(key)
    else
      {:error, :passkey_unavailable} = error -> error
      _ -> {:error, :invalid_credential}
    end
  rescue
    _error -> {:error, :invalid_credential}
  end

  def verify_authentication(_credential, _challenge), do: {:error, :invalid_credential}

  # Existing discoverable credentials used the textual account UUID as handle.
  # Older clients may omit the handle; in that case the unique key ID still
  # determines the account. A supplied handle must match the stored owner.
  defp handle_matches?(response, account_id) do
    case Map.get(response, "userHandle") do
      nil -> true
      encoded -> decode(encoded) == {:ok, account_id}
    end
  end

  defp registration_id_matches?(%{"id" => id}, key_id), do: decode(id) == {:ok, key_id}
  defp registration_id_matches?(_credential, _key_id), do: true

  defp discoverable?(%{"clientExtensionResults" => %{"credProps" => %{"rk" => value}}}),
    do: value not in [false, "false"]

  defp discoverable?(_credential), do: true

  # This is the deployed database representation, never a client-provided term.
  defp stored_key(binary) when is_binary(binary) do
    case :erlang.binary_to_term(binary, [:safe]) do
      cose when is_map(cose) -> {:ok, cose}
      _ -> {:error, :invalid_credential}
    end
  rescue
    ArgumentError -> {:error, :invalid_credential}
  end

  defp stored_key(_), do: {:error, :invalid_credential}

  defp url64(binary), do: Base.url_encode64(binary, padding: false)
  defp decode(value) when is_binary(value), do: Base.url_decode64(value, padding: false)
  defp decode(_value), do: :error
end
