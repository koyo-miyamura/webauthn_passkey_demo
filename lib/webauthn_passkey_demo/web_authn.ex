defmodule WebauthnPasskeyDemo.WebAuthn do
  @moduledoc """
  Wax 0.7.2 に WebAuthn ceremony のプロトコル検証を委譲し、JSON と永続化形式を変換します。

  Wax が確認する Challenge、Origin、RP ID、UP / UV、許可済み Credential、署名、attestation を
  ここでは再検証しません。ブラウザー JSON の Base64URL、`id` / `rawId` の整合性、
  `crossOrigin`、アプリ内 User Handle と保存形式はこのモジュールで扱います。
  """

  alias WebauthnPasskeyDemo.Accounts.Credential

  @allowed_cose_algs [-7, -257]
  @max_credential_id_bytes 1023
  @user_handle_bytes 32

  @doc "新規 User の User Handle と username から登録ChallengeとJSON optionsを生成します。"
  def registration_challenge(username, user_handle, exclude_ids \\ [])

  def registration_challenge(username, user_handle, exclude_ids)
      when is_binary(username) and is_binary(user_handle) and is_list(exclude_ids) do
    if byte_size(user_handle) == @user_handle_bytes do
      config = webauthn_config!()

      challenge =
        Wax.new_registration_challenge(
          common_options(config) ++ [attestation: "none", trusted_attestation_types: [:none]]
        )

      options = %{
        challenge: encode(challenge.bytes),
        rp: %{id: challenge.rp_id, name: config.rp_name},
        user: %{id: encode(user_handle), name: username, displayName: username},
        pubKeyCredParams: Enum.map(challenge.allowed_cose_algs, &%{type: "public-key", alg: &1}),
        authenticatorSelection: %{
          residentKey: "preferred",
          userVerification: challenge.user_verification
        },
        attestation: challenge.attestation,
        timeout: config.timeout * 1000,
        excludeCredentials: Enum.map(exclude_ids, &%{type: "public-key", id: encode(&1)})
      }

      {:ok, challenge, options}
    else
      {:error, :invalid_payload}
    end
  end

  def registration_challenge(_username, _user_handle, _exclude_ids),
    do: {:error, :invalid_payload}

  @doc "保存済みCredentialから認証ChallengeとallowCredentials optionsを生成します。"
  def authentication_challenge(credentials) when is_list(credentials) and credentials != [] do
    with {:ok, allowed_credentials} <- allowed_credentials(credentials) do
      config = webauthn_config!()

      challenge =
        Wax.new_authentication_challenge(
          common_options(config) ++ [allow_credentials: allowed_credentials]
        )

      options = %{
        challenge: encode(challenge.bytes),
        rpId: challenge.rp_id,
        allowCredentials:
          Enum.map(challenge.allow_credentials, fn {credential_id, _key} ->
            %{type: "public-key", id: encode(credential_id)}
          end),
        userVerification: challenge.user_verification,
        timeout: config.timeout * 1000
      }

      {:ok, challenge, options}
    end
  end

  def authentication_challenge(_credentials), do: {:error, :no_credentials}

  @doc "Waxでattestationを検証し、Credentialを保存する属性へ変換します。"
  def verify_registration(response, %Wax.Challenge{type: :attestation} = challenge)
      when is_map(response) do
    with {:ok, credential_id} <- response_credential_id(response),
         {:ok, response_body} <- response_body(response),
         {:ok, client_data_json} <- decode_field(response_body, "clientDataJSON"),
         :ok <- same_origin?(client_data_json),
         {:ok, attestation_object} <- decode_field(response_body, "attestationObject"),
         {:ok, {auth_data, _attestation_result}} <-
           safe_wax_call(fn -> Wax.register(attestation_object, client_data_json, challenge) end),
         %Wax.AttestedCredentialData{
           credential_id: ^credential_id,
           credential_public_key: cose_key
         } <- auth_data.attested_credential_data,
         true <- supported_public_key?(cose_key) do
      {:ok,
       %{
         external_id: credential_id,
         public_key: :erlang.term_to_binary(cose_key),
         sign_count: auth_data.sign_count
       }}
    else
      _ -> {:error, :registration_failed}
    end
  end

  def verify_registration(_response, _challenge), do: {:error, :registration_failed}

  @doc "Waxでassertionを検証し、Accountsの再確認に必要な値を返します。"
  def verify_authentication(response, %Wax.Challenge{type: :authentication} = challenge)
      when is_map(response) do
    with {:ok, credential_id} <- response_credential_id(response),
         {:ok, response_body} <- response_body(response),
         {:ok, client_data_json} <- decode_field(response_body, "clientDataJSON"),
         :ok <- same_origin?(client_data_json),
         {:ok, authenticator_data} <- decode_field(response_body, "authenticatorData"),
         {:ok, signature} <- decode_field(response_body, "signature"),
         {:ok, user_handle} <- decode_user_handle(response_body),
         {:ok, auth_data} <-
           safe_wax_call(fn ->
             Wax.authenticate(
               credential_id,
               authenticator_data,
               signature,
               client_data_json,
               challenge
             )
           end) do
      {:ok,
       %{
         credential_id: credential_id,
         user_handle: user_handle,
         sign_count: auth_data.sign_count
       }}
    else
      _ -> {:error, :authentication_failed}
    end
  end

  def verify_authentication(_response, _challenge), do: {:error, :authentication_failed}

  @doc "保存済みETF公開鍵を安全に復元し、このアプリが扱う公開鍵形式か確認します。"
  def decode_stored_public_key(encoded) when is_binary(encoded) do
    try do
      case :erlang.binary_to_term(encoded, [:safe]) do
        cose_key when is_map(cose_key) ->
          if supported_public_key?(cose_key),
            do: {:ok, cose_key},
            else: {:error, :invalid_public_key}

        _ ->
          {:error, :invalid_public_key}
      end
    rescue
      ArgumentError -> {:error, :invalid_public_key}
    end
  end

  def decode_stored_public_key(_encoded), do: {:error, :invalid_public_key}

  defp webauthn_config! do
    config = Application.fetch_env!(:webauthn_passkey_demo, :webauthn)

    %{
      origin: Keyword.fetch!(config, :origin),
      rp_id: Keyword.fetch!(config, :rp_id),
      rp_name: Keyword.fetch!(config, :rp_name),
      timeout: Keyword.fetch!(config, :timeout)
    }
  end

  defp common_options(config) do
    [
      origin: config.origin,
      rp_id: config.rp_id,
      timeout: config.timeout,
      user_verification: "required",
      allowed_cose_algs: @allowed_cose_algs
    ]
  end

  defp allowed_credentials(credentials) do
    Enum.reduce_while(credentials, {:ok, []}, fn
      %Credential{external_id: credential_id, public_key: stored_public_key}, {:ok, acc}
      when is_binary(credential_id) and byte_size(credential_id) in 1..@max_credential_id_bytes ->
        case decode_stored_public_key(stored_public_key) do
          {:ok, cose_key} -> {:cont, {:ok, [{credential_id, cose_key} | acc]}}
          {:error, _reason} -> {:halt, {:error, :invalid_public_key}}
        end

      _credential, _acc ->
        {:halt, {:error, :invalid_public_key}}
    end)
    |> case do
      {:ok, allowed} when allowed != [] -> {:ok, Enum.reverse(allowed)}
      _ -> {:error, :no_credentials}
    end
  end

  defp response_credential_id(response) do
    with "public-key" <- Map.get(response, "type"),
         {:ok, id} <- decode_field(response, "id"),
         {:ok, raw_id} <- decode_field(response, "rawId"),
         true <- id == raw_id,
         true <- byte_size(raw_id) in 1..@max_credential_id_bytes do
      {:ok, raw_id}
    else
      _ -> {:error, :invalid_payload}
    end
  end

  defp response_body(response) do
    case Map.get(response, "response") do
      body when is_map(body) -> {:ok, body}
      _ -> {:error, :invalid_payload}
    end
  end

  defp decode_user_handle(response_body) do
    case Map.get(response_body, "userHandle") do
      nil ->
        {:ok, nil}

      _encoded ->
        with {:ok, user_handle} <- decode_field(response_body, "userHandle"),
             true <- byte_size(user_handle) == @user_handle_bytes do
          {:ok, user_handle}
        else
          _ -> {:error, :invalid_payload}
        end
    end
  end

  defp decode_field(map, key) do
    case Map.get(map, key) do
      encoded when is_binary(encoded) -> Base.url_decode64(encoded, padding: false)
      _ -> {:error, :invalid_payload}
    end
  end

  defp same_origin?(client_data_json) do
    with {:ok, client_data} when is_map(client_data) <- Jason.decode(client_data_json),
         false <- Map.get(client_data, "crossOrigin", false) do
      :ok
    else
      _ -> {:error, :cross_origin_not_allowed}
    end
  end

  # Wax 0.7.2で検証されない保存用COSE keyの形だけを制限します。曲線上の点・署名はWaxに委ねます。
  defp supported_public_key?(%{3 => -7, 1 => 2, -1 => 1, -2 => x, -3 => y} = cose_key)
       when map_size(cose_key) == 5 and is_binary(x) and byte_size(x) == 32 and is_binary(y) and
              byte_size(y) == 32,
       do: true

  defp supported_public_key?(%{3 => -257, 1 => 3, -1 => modulus, -2 => exponent} = cose_key)
       when map_size(cose_key) == 4 and is_binary(modulus) and byte_size(modulus) in 256..512 and
              is_binary(exponent) and byte_size(exponent) in 1..8 do
    <<leading_byte, _::binary>> = modulus
    exponent_value = :binary.decode_unsigned(exponent)

    leading_byte >= 128 and exponent_value > 1 and rem(exponent_value, 2) == 1
  end

  defp supported_public_key?(_cose_key), do: false

  defp encode(value), do: Base.url_encode64(value, padding: false)

  defp safe_wax_call(fun) do
    fun.()
  rescue
    _error in [ArgumentError, CaseClauseError, FunctionClauseError, MatchError, ErlangError] ->
      {:error, :invalid_payload}
  end
end
