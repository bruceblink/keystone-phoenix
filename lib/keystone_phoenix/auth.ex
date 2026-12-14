defmodule KeystonePhoenix.Auth do
  @moduledoc "Local password authentication and refresh token rotation."

  alias KeystonePhoenix.Auth.{Captcha, LoginAuthorization, Mfa, Session, SessionAccess, Token}
  alias KeystonePhoenix.Params
  alias KeystonePhoenix.User

  @spec login(String.t(), String.t(), boolean(), String.t() | nil, String.t() | nil) ::
          {:ok, map()} | {:error, atom()}
  def login(username, password, force_login \\ false, captcha_code \\ nil, captcha_key \\ nil)

  def login(username, password, force_login, captcha_code, captcha_key)
      when is_binary(username) and is_binary(password) and is_boolean(force_login) do
    with :ok <- Captcha.validate(captcha_code, captcha_key),
         {:ok, plaintext_password} <- Token.decrypt_password(password) do
      login_plaintext(username, plaintext_password, force_login)
    else
      {:error, reason}
      when reason in [:captcha_required, :captcha_invalid, :captcha_expired, :unavailable] ->
        {:error, reason}

      _ ->
        {:error, :invalid_credentials}
    end
  end

  def login(_username, _password, _force_login, _captcha_code, _captcha_key),
    do: {:error, :invalid_credentials}

  @doc "Authenticates an API login and returns a short-lived MFA challenge when required."
  @spec login_api(
          String.t(),
          String.t(),
          boolean(),
          String.t() | nil,
          String.t() | nil,
          String.t()
        ) ::
          {:ok, map()} | {:mfa_required, map()} | {:error, atom()}
  def login_api(username, password, force_login, captcha_code, captcha_key, client_id \\ "web")

  def login_api(
        username,
        password,
        force_login,
        captcha_code,
        captcha_key,
        client_id
      )
      when is_binary(username) and is_binary(password) and is_boolean(force_login) and
             is_binary(client_id) do
    with :ok <- Captcha.validate(captcha_code, captcha_key),
         {:ok, plaintext_password} <- api_password(password),
         {:ok, candidate} <- User.get_user_by_username(username),
         {:ok, result} <-
           Session.with_user_lock(candidate.user_id, fn ->
             authenticate_api_login(
               candidate.user_id,
               plaintext_password,
               force_login,
               client_id,
               :api
             )
           end) do
      case result do
        {:mfa_required, challenge} -> {:mfa_required, challenge}
        {:authenticated, tokens} -> {:ok, tokens}
      end
    else
      {:error, reason}
      when reason in [:captcha_required, :captcha_invalid, :captcha_expired, :unavailable] ->
        {:error, reason}

      {:error, :mfa_enrollment_required} ->
        {:error, :mfa_enrollment_required}

      {:error, :validation_failed} ->
        {:error, :validation_failed}

      {:error, reason}
      when reason in [:already_logged_in, :precondition_required, :token_configuration] ->
        {:error, reason}

      _ ->
        {:error, :invalid_credentials}
    end
  end

  def login_api(_username, _password, _force_login, _captcha_code, _captcha_key, _client_id),
    do: {:error, :invalid_credentials}

  # admin-web 与 Native API 直接提交 HTTPS 请求体中的密码；同时保留旧客户端的 RSA 密文兼容。
  defp api_password(password) do
    case Token.decrypt_password(password) do
      {:ok, plaintext} -> {:ok, plaintext}
      {:error, :invalid_password} -> {:ok, password}
    end
  end

  @doc "Verifies the initial password and replaces it through the self scope."
  @spec change_initial_password(String.t(), String.t(), String.t()) ::
          {:ok, map()} | {:error, atom() | term()}
  def change_initial_password(username, current_password, new_password)
      when is_binary(username) and is_binary(current_password) and is_binary(new_password) do
    case User.get_user_by_username(username) do
      {:ok, user} ->
        cond do
          user.status != 1 ->
            {:error, :invalid_credentials}

          not Bcrypt.verify_pass(current_password, user.password || "") ->
            {:error, :invalid_credentials}

          not user.must_change_password ->
            {:error, :password_change_not_required}

          Bcrypt.verify_pass(new_password, user.password || "") ->
            {:error, :same_password}

          true ->
            User.update_password(
              user.user_id,
              %{"oldPassword" => current_password, "newPassword" => new_password},
              authorization: %{principal: %{user_id: user.user_id}}
            )
            |> case do
              {:ok, _updated} -> {:ok, %{"updated" => true}}
              other -> other
            end
        end

      {:error, :not_found} ->
        {:error, :invalid_credentials}
    end
  end

  def change_initial_password(_username, _current_password, _new_password),
    do: {:error, :validation_failed}

  @doc "Completes a login MFA challenge and creates the authenticated session."
  @spec complete_mfa_login(String.t(), String.t(), String.t(), String.t(), boolean(), tuple()) ::
          {:ok, map()} | {:error, atom()}
  def complete_mfa_login(
        username,
        challenge_id,
        client_id,
        code,
        force_login,
        ip_address,
        mode \\ :api
      )
      when mode in [:api, :liveview] do
    with {:ok, user} <- User.get_user_by_username(username),
         true <- user.status == 1,
         {:ok, result} <-
           Session.with_user_lock(user.user_id, fn ->
             with {:ok, verification} <-
                    Mfa.verify_login(user.user_id, challenge_id, client_id, code, ip_address),
                  {:ok, tokens} <-
                    issue_pair(
                      user,
                      force_login,
                      client_id,
                      verification.assurance,
                      [
                        verification.amr
                      ],
                      mode
                    ),
                  :ok <-
                    SessionAccess.mark_mfa_verified(
                      user.user_id,
                      tokens.session_id,
                      client_id,
                      verification
                    ) do
               {:ok,
                %{
                  tokens: tokens,
                  verification: verification
                }}
             end
           end) do
      {:ok, result}
    else
      false -> {:error, :invalid_credentials}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Returns the active session context represented by an access token."
  @spec session_context(String.t()) ::
          {:ok, map()} | {:error, :invalid_token | :authorization_unavailable}
  def session_context(token) when is_binary(token) do
    with {:ok, claims} <- Token.verify(token, Token.access_type()),
         {:ok, session_id} <- canonical_session_id(claims["sid"]),
         {:ok, user} <- authenticate_access_token(token) do
      {:ok,
       %{
         user: user,
         session_id: session_id,
         client_id: claims["client_id"],
         # 将已验证 access token ID 交给 LiveView 的近期认证检查，绑定当前会话版本。
         access_token_id: Token.session_access_token_id(claims),
         authentication_level: claims["aal"],
         amr: claims["amr"]
       }}
    else
      {:error, :authorization_unavailable} = error -> error
      _ -> {:error, :invalid_token}
    end
  end

  def session_context(_token), do: {:error, :invalid_token}

  @doc "用当前 access token 完成 step-up，并签发短时 AAL2 access token。"
  def complete_mfa_step_up(token, challenge_id, code, ip_address) do
    with {:ok, claims} <- Token.verify(token, Token.access_type()),
         {:ok, user_id} <- parse_user_id(claims["sub"]),
         session_id when is_binary(session_id) <- claims["sid"],
         client_id when is_binary(client_id) <- claims["client_id"],
         access_token_id when is_binary(access_token_id) <- Token.session_access_token_id(claims),
         {:ok, user} <- User.get_user(user_id),
         true <- user.status == 1 and user.permission_version == claims["permission_version"],
         :ok <- SessionAccess.check_active_access(user_id, access_token_id),
         {:ok, verification} <-
           Mfa.verify_step_up(user_id, challenge_id, client_id, session_id, code, ip_address),
         {:ok, access} <-
           Token.issue_with_amr(
             user,
             Token.access_type(),
             session_id,
             nil,
             "AAL2",
             client_id,
             [verification.amr]
           ),
         :ok <-
           SessionAccess.replace_access_token(
             user_id,
             session_id,
             access_token_id,
             access.jti,
             verification,
             client_id,
             {claims["permission_version"], claims["exp"]}
           ) do
      {:ok,
       %{
         token: access.token,
         expires_in: access.expires_in,
         authentication_level: verification.assurance,
         amr: verification.amr
       }}
    else
      {:error, reason} -> {:error, reason}
      _ -> {:error, :invalid_token}
    end
  rescue
    _error in [DBConnection.ConnectionError, DBConnection.OwnershipError, Postgrex.Error] ->
      {:error, :authorization_unavailable}
  end

  @doc "Updates a user's MFA requirement and revokes sessions after a policy change."
  @spec set_mfa_policy(String.t(), boolean()) :: {:ok, map()} | {:error, atom()}
  def set_mfa_policy(user_id, required) when is_boolean(required) do
    with {:ok, user_id} <- parse_user_id(user_id),
         {:ok, :ok} <- Mfa.set_required(user_id, required) do
      Session.revoke_account(user_id)
      {:ok, %{"userId" => user_id, "required" => required}}
    else
      {:error, :invalid_token} -> {:error, :validation_failed}
      {:error, reason} -> {:error, reason}
    end
  end

  def set_mfa_policy(_user_id, _required), do: {:error, :validation_failed}

  @doc "Verifies the current password before rotating MFA recovery codes."
  @spec rotate_mfa_recovery_codes(map(), String.t()) :: {:ok, list()} | {:error, atom()}
  def rotate_mfa_recovery_codes(user, current_password)
      when is_map(user) and is_binary(current_password) do
    if Bcrypt.verify_pass(current_password, Map.get(user, :password) || "") do
      Mfa.rotate_recovery_codes(user.user_id)
    else
      {:error, :invalid_credentials}
    end
  end

  def rotate_mfa_recovery_codes(_user, _current_password),
    do: {:error, :invalid_credentials}

  defp authenticate_api_login(user_id, plaintext_password, force_login, client_id, mode) do
    with {:ok, user} <- User.get_user(user_id),
         true <- user.status == 1,
         true <- Bcrypt.verify_pass(plaintext_password, user.password || ""),
         # 首次改密完成前，不创建 MFA 挑战或认证会话。
         false <- user.must_change_password,
         {:ok, preparation} <- Mfa.prepare_login(user.user_id, client_id) do
      case preparation do
        %{required: true, challenge: challenge} when is_map(challenge) ->
          {:ok, {:mfa_required, challenge}}

        %{required: true, challenge: nil} ->
          {:error, :mfa_enrollment_required}

        _ ->
          with {:ok, tokens} <- issue_pair(user, force_login, client_id, "AAL1", nil, mode) do
            {:ok, {:authenticated, tokens}}
          end
      end
    else
      {:error, :not_found} -> {:error, :invalid_credentials}
      false -> {:error, :invalid_credentials}
      true -> {:error, :precondition_required}
      {:error, reason} -> {:error, reason}
    end
  end

  defp canonical_session_id(value) do
    case parse_user_id(value) do
      {:ok, id} -> {:ok, id}
      _ -> {:error, :invalid_token}
    end
  end

  @doc "Authenticates a password already received over a LiveView session."
  @spec login_plaintext(String.t(), String.t(), boolean()) ::
          {:ok, map()} | {:mfa_required, map()} | {:error, atom()}
  def login_plaintext(username, password, force_login \\ false, mode \\ :api)

  def login_plaintext(username, password, force_login, mode)
      when is_binary(username) and is_binary(password) and is_boolean(force_login) and
             mode in [:api, :liveview] do
    with {:ok, candidate} <- User.get_user_by_username(username),
         {:ok, result} <-
           Session.with_user_lock(candidate.user_id, fn ->
             authenticate_api_login(candidate.user_id, password, force_login, "web", mode)
           end) do
      case result do
        {:mfa_required, challenge} ->
          {:mfa_required, %{challenge: challenge, username: candidate.username}}

        {:authenticated, tokens} ->
          {:ok, tokens}
      end
    else
      {:error, reason}
      when reason in [
             :unavailable,
             :token_configuration,
             :already_logged_in,
             :precondition_required
           ] ->
        {:error, reason}

      {:error, :mfa_enrollment_required} ->
        {:error, :mfa_enrollment_required}

      _ ->
        {:error, :invalid_credentials}
    end
  end

  def login_plaintext(_username, _password, _force_login, _mode),
    do: {:error, :invalid_credentials}

  @doc "使用已经验证的 OIDC 用户主体创建本地会话。"
  @spec login_oidc_user(map(), String.t()) ::
          {:ok, map()} | {:mfa_required, map()} | {:error, atom()}
  def login_oidc_user(user, client_id \\ "oidc")

  def login_oidc_user(user, client_id) when is_map(user) and is_binary(client_id) do
    with {:ok, preparation} <- Mfa.prepare_login(user.user_id, client_id) do
      case preparation do
        %{required: true, challenge: challenge} when is_map(challenge) ->
          {:mfa_required, %{challenge: challenge, username: user.username}}

        %{required: true, challenge: nil} ->
          {:error, :mfa_enrollment_required}

        _ ->
          issue_pair(user, false, client_id)
      end
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def login_oidc_user(_user, _client_id), do: {:error, :invalid_external_identity}

  @doc "使用已经验证的 WebAuthn 账户创建 AAL2 本地会话。"
  @spec login_passkey_user(String.t(), String.t()) :: {:ok, map()} | {:error, atom()}
  def login_passkey_user(user_id, client_id \\ "passkey")

  def login_passkey_user(user_id, client_id) when is_binary(user_id) and is_binary(client_id) do
    with {:ok, user} <- User.get_user(user_id),
         true <- user.status == 1,
         {:ok, tokens} <- issue_pair(user, false, client_id, "AAL2", ["webauthn"]) do
      {:ok, tokens}
    else
      false -> {:error, :invalid_credentials}
      {:error, reason} -> {:error, reason}
    end
  end

  def login_passkey_user(_user_id, _client_id), do: {:error, :invalid_credentials}

  @spec refresh(String.t()) :: {:ok, map()} | {:error, atom()}
  def refresh(refresh_token) when is_binary(refresh_token) do
    with {:ok, claims} <- Token.verify(refresh_token, Token.refresh_type()),
         {:ok, user_id} <- parse_user_id(claims["sub"]),
         jti when is_binary(jti) <- claims["jti"],
         session_id when is_binary(session_id) <- claims["sid"],
         {:ok, tokens} <-
           Session.rotate(user_id, jti, session_id, refresh_token, fn user, session ->
             # 等待数据库锁期间，原 JWT 也可能到期。
             if claims["exp"] > System.system_time(:second),
               do: issue_pair_for_session(user, session),
               else: {:error, :invalid_refresh_token}
           end) do
      {:ok, tokens}
    else
      {:error, :unavailable} -> {:error, :unavailable}
      _ -> {:error, :invalid_refresh_token}
    end
  end

  def refresh(_refresh_token), do: {:error, :invalid_refresh_token}

  @spec logout(String.t()) :: :ok
  def logout(refresh_token) when is_binary(refresh_token) do
    with {:ok, claims} <- Token.verify(refresh_token, Token.refresh_type()),
         {:ok, user_id} <- parse_user_id(claims["sub"]),
         jti when is_binary(jti) <- claims["jti"] do
      Session.revoke(user_id, jti)
    else
      _ -> :ok
    end
  end

  def logout(_refresh_token), do: :ok

  @doc "Revokes the refresh session referenced by an authenticated access token."
  @spec logout_access(String.t()) :: :ok
  def logout_access(token) when is_binary(token) do
    with {:ok, claims} <- Token.verify(token, Token.access_type()),
         {:ok, _user_id} <- parse_user_id(claims["sub"]),
         session_id when is_binary(session_id) <- claims["sid"] do
      Session.revoke_session(session_id)
    else
      _ -> :ok
    end
  end

  def logout_access(_token), do: :ok

  @spec authenticate_access_token(String.t()) ::
          {:ok, map()} | {:error, :invalid_token | :authorization_unavailable}
  def authenticate_access_token(token) do
    with {:ok, claims} <- Token.verify(token, Token.access_type()),
         {:ok, user_id} <- parse_user_id(claims["sub"]),
         access_token_id when is_binary(access_token_id) <- Token.session_access_token_id(claims),
         permission_version when is_integer(permission_version) <- claims["permission_version"],
         :ok <- SessionAccess.check_active_access(user_id, access_token_id),
         {:ok, user} <- User.get_user(user_id),
         true <- user.status == 1 and user.permission_version == permission_version do
      {:ok, user}
    else
      {:error, :authorization_unavailable} = error -> error
      _ -> {:error, :invalid_token}
    end
  rescue
    _error in [DBConnection.ConnectionError, DBConnection.OwnershipError, Postgrex.Error] ->
      {:error, :authorization_unavailable}
  end

  @doc "Builds the frontend-compatible current login user payload."
  @spec current_login_user(map()) :: map()
  def current_login_user(user) do
    {:ok, payload} = LoginAuthorization.current_login_user_result(user)
    payload
  end

  @doc "保留完整登录资料读取的授权与普通存储故障。"
  def current_login_user_result(user), do: LoginAuthorization.current_login_user_result(user)

  @doc "生成 LiveView 身份校验所需字段，避免读取岗位、部门等展示关联。"
  def current_login_authorization(user),
    do: LoginAuthorization.current_login_authorization(user)

  defp issue_pair(user, force_login, client_id),
    do: issue_pair(user, force_login, client_id, "AAL1", nil)

  defp issue_pair(user, force_login, client_id, authentication_level, amr, mode \\ :api) do
    session_id = Session.new_session_id()

    with {:ok, projection} <- LoginAuthorization.prepare_session(user, mode),
         {:ok, refresh} <-
           Token.issue_with_amr(
             user,
             Token.refresh_type(),
             session_id,
             nil,
             authentication_level,
             client_id,
             amr
           ),
         {:ok, access} <-
           Token.issue_with_amr(
             user,
             Token.access_type(),
             session_id,
             nil,
             authentication_level,
             client_id,
             amr
           ),
         :ok <-
           Session.occupy(
             user.user_id,
             refresh.jti,
             access.jti,
             refresh.expires_in,
             force_login,
             session_id,
             client_id,
             refresh.token
           ) do
      issue_access_pair(refresh, access, session_id, client_id, projection)
    else
      {:error, :already_logged_in} ->
        {:error, :already_logged_in}

      {:error, {:token_configuration, _reason}} ->
        {:error, :token_configuration}

      {:error, reason}
      when reason in [:unavailable, :authorization_unavailable, :service_unavailable] ->
        {:error, :unavailable}
    end
  end

  defp issue_access_pair(refresh, access, session_id, client_id, projection) do
    {:ok,
     Map.merge(projection, %{
       token: access.token,
       refresh_token: refresh.token,
       expires_in: access.expires_in,
       refresh_expires_in: refresh.expires_in,
       refresh_jti: refresh.jti,
       access_token_id: access.jti,
       session_id: session_id,
       client_id: client_id
     })}
  end

  defp issue_pair_for_session(user, session) do
    refresh_ttl = DateTime.diff(session.refresh_expires_at, DateTime.utc_now(), :second)

    if refresh_ttl <= 0 do
      {:error, :invalid_refresh_token}
    else
      with {:ok, refresh} <-
             Token.issue(
               user,
               Token.refresh_type(),
               session.id,
               refresh_ttl,
               "AAL1",
               session.client_id
             ),
           {:ok, access} <-
             Token.issue(user, Token.access_type(), session.id, nil, "AAL1", session.client_id) do
        {:ok,
         %{
           token: access.token,
           refresh_token: refresh.token,
           expires_in: access.expires_in,
           refresh_expires_in: refresh.expires_in,
           refresh_jti: refresh.jti,
           access_token_id: access.jti,
           session_id: session.id,
           client_id: session.client_id
         }}
      end
    end
  end

  defp parse_user_id(value) when is_binary(value) do
    case Params.parse_uuid(value) do
      {:ok, user_id} -> {:ok, user_id}
      :error -> {:error, :invalid_token}
    end
  end

  defp parse_user_id(_value), do: {:error, :invalid_token}
end
