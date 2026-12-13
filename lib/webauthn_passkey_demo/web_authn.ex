defmodule WebauthnPasskeyDemo.WebAuthn do
  @moduledoc """
  Wax 0.7.2 と WebAuthn JSON の変換・検証境界を担当します。

  RP ID と Origin はサーバー設定だけから取得します。クライアント値はサイズ・型を
  検査してから Wax に渡し、署名検証済みの情報だけを永続化形式へ変換します。
  """

  alias WebauthnPasskeyDemo.Accounts.Credential

  @allowed_cose_algs [-7, -257]
  @max_credential_id_bytes 1023
  @max_client_data_bytes 16_384
  @max_attestation_bytes 220_000
  @max_authenticator_data_bytes 4096
  @max_signature_bytes 1024
  @max_sign_count 4_294_967_295

  @doc "新規 User の User Handle と username から登録ChallengeとJSON optionsを生成します。"
  def registration_challenge(username, user_handle, exclude_ids \\ [])

  def registration_challenge(username, user_handle, exclude_ids)
      when is_binary(username) and is_binary(user_handle) and is_list(exclude_ids) do
    if byte_size(user_handle) == 32 and valid_excluded_ids?(exclude_ids) do
      config = webauthn_config!()

      challenge =
        Wax.new_registration_challenge(
          common_options(config) ++
            [attestation: "none", trusted_attestation_types: [:none]]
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

  @doc "対象 User の Credential から認証ChallengeとallowCredentials optionsを生成します。"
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

  @doc "Wax で attestation を検証し、保存可能な Credential 属性へ変換します。"
  def verify_registration(response, %Wax.Challenge{type: :attestation} = challenge)
      when is_map(response) do
    with {:ok, credential_id} <- response_credential_id(response),
         {:ok, response_body} <- response_body(response),
         {:ok, client_data_raw} <-
           decode_field(response_body, "clientDataJSON", 1, @max_client_data_bytes),
         :ok <- validate_client_data(client_data_raw, "webauthn.create", challenge.bytes),
         {:ok, attestation_object} <-
           decode_field(response_body, "attestationObject", 1, @max_attestation_bytes),
         {:ok, {auth_data, _attestation_result}} <-
           safe_wax_call(fn -> Wax.register(attestation_object, client_data_raw, challenge) end),
         %Wax.AttestedCredentialData{
           credential_id: ^credential_id,
           credential_public_key: cose_key
         } <-
           auth_data.attested_credential_data,
         true <- valid_cose_key?(cose_key),
         true <- valid_sign_count?(auth_data.sign_count) do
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

  @doc "Wax で assertion の署名を検証し、DB 再確認に必要な値を返します。"
  def verify_authentication(response, %Wax.Challenge{type: :authentication} = challenge)
      when is_map(response) do
    with {:ok, credential_id} <- response_credential_id(response),
         true <- allowed_credential?(challenge, credential_id),
         {:ok, response_body} <- response_body(response),
         {:ok, client_data_raw} <-
           decode_field(response_body, "clientDataJSON", 1, @max_client_data_bytes),
         :ok <- validate_client_data(client_data_raw, "webauthn.get", challenge.bytes),
         {:ok, authenticator_data} <-
           decode_field(response_body, "authenticatorData", 1, @max_authenticator_data_bytes),
         {:ok, signature} <- decode_field(response_body, "signature", 1, @max_signature_bytes),
         {:ok, user_handle} <- decode_user_handle(response_body),
         {:ok, auth_data} <-
           safe_wax_call(fn ->
             Wax.authenticate(
               credential_id,
               authenticator_data,
               signature,
               client_data_raw,
               challenge
             )
           end),
         true <- valid_sign_count?(auth_data.sign_count) do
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

  @doc "保存済み ETF 公開鍵を安全に復元し、許可対象アルゴリズムと鍵形式を検証します。"
  def decode_stored_public_key(encoded) when is_binary(encoded) do
    try do
      case :erlang.binary_to_term(encoded, [:safe]) do
        cose_key when is_map(cose_key) ->
          if valid_cose_key?(cose_key), do: {:ok, cose_key}, else: {:error, :invalid_public_key}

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
        with {:ok, cose_key} <- decode_stored_public_key(stored_public_key) do
          {:cont, {:ok, [{credential_id, cose_key} | acc]}}
        else
          _ -> {:halt, {:error, :invalid_public_key}}
        end

      _credential, _acc ->
        {:halt, {:error, :invalid_public_key}}
    end)
    |> case do
      {:ok, allowed} when allowed != [] -> {:ok, Enum.reverse(allowed)}
      _ -> {:error, :no_credentials}
    end
  end

  defp valid_excluded_ids?(ids) do
    Enum.all?(ids, fn id ->
      is_binary(id) and byte_size(id) in 1..@max_credential_id_bytes
    end)
  end

  defp response_credential_id(response) do
    with "public-key" <- Map.get(response, "type"),
         {:ok, id} <- decode_field(response, "id", 1, @max_credential_id_bytes),
         {:ok, raw_id} <- decode_field(response, "rawId", 1, @max_credential_id_bytes),
         true <- id == raw_id,
         true <- is_map(Map.get(response, "clientExtensionResults")) do
      {:ok, id}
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
      nil -> {:ok, nil}
      _encoded -> decode_field(response_body, "userHandle", 32, 32)
    end
  end

  defp decode_field(map, key, min_size, max_size) do
    case Map.get(map, key) do
      encoded when is_binary(encoded) ->
        with {:ok, value} <- Base.url_decode64(encoded, padding: false),
             true <- byte_size(value) >= min_size and byte_size(value) <= max_size do
          {:ok, value}
        else
          _ -> {:error, :invalid_payload}
        end

      _ ->
        {:error, :invalid_payload}
    end
  end

  defp validate_client_data(raw_data, expected_type, expected_challenge) do
    with {:ok, client_data} when is_map(client_data) <- Jason.decode(raw_data),
         ^expected_type <- Map.get(client_data, "type"),
         {:ok, challenge} <- decode_client_challenge(client_data),
         true <- challenge == expected_challenge,
         :ok <- validate_cross_origin(client_data) do
      :ok
    else
      _ -> {:error, :invalid_payload}
    end
  end

  defp decode_client_challenge(client_data) do
    case Map.get(client_data, "challenge") do
      challenge when is_binary(challenge) -> Base.url_decode64(challenge, padding: false)
      _ -> {:error, :invalid_payload}
    end
  end

  defp validate_cross_origin(client_data) do
    case Map.fetch(client_data, "crossOrigin") do
      :error -> :ok
      {:ok, false} -> :ok
      _ -> {:error, :cross_origin_not_allowed}
    end
  end

  defp allowed_credential?(challenge, credential_id) do
    Enum.any?(challenge.allow_credentials, fn {allowed_id, _cose_key} ->
      allowed_id == credential_id
    end)
  end

  defp valid_cose_key?(%{3 => -7, 1 => 2, -1 => 1, -2 => x, -3 => y} = cose_key)
       when map_size(cose_key) == 5 and is_binary(x) and byte_size(x) == 32 and
              is_binary(y) and byte_size(y) == 32 do
    valid_p256_point?(x, y)
  end

  defp valid_cose_key?(%{3 => -257, 1 => 3, -1 => modulus, -2 => exponent} = cose_key)
       when map_size(cose_key) == 4 and is_binary(modulus) and byte_size(modulus) in 256..512 and
              is_binary(exponent) and byte_size(exponent) in 1..8 do
    <<leading_byte, _::binary>> = modulus
    exponent_value = :binary.decode_unsigned(exponent)

    leading_byte >= 128 and exponent_value > 1 and rem(exponent_value, 2) == 1
  end

  defp valid_cose_key?(_cose_key), do: false

  defp valid_p256_point?(x, y) do
    {_public_point, private_key} = :crypto.generate_key(:ecdh, :secp256r1)

    shared_secret =
      :crypto.compute_key(:ecdh, <<4, x::binary, y::binary>>, private_key, :secp256r1)

    byte_size(shared_secret) == 32
  rescue
    ArgumentError -> false
    ErlangError -> false
  end

  defp valid_sign_count?(count), do: is_integer(count) and count >= 0 and count <= @max_sign_count

  defp encode(value), do: Base.url_encode64(value, padding: false)

  defp safe_wax_call(fun) do
    fun.()
  rescue
    ArgumentError -> {:error, :invalid_payload}
    FunctionClauseError -> {:error, :invalid_payload}
    MatchError -> {:error, :invalid_payload}
    CaseClauseError -> {:error, :invalid_payload}
    ErlangError -> {:error, :invalid_payload}
  end
end
