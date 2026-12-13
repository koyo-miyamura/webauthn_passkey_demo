defmodule WebauthnPasskeyDemo.WebAuthnTest do
  use ExUnit.Case, async: true

  alias WebauthnPasskeyDemo.Accounts.Credential
  alias WebauthnPasskeyDemo.WebAuthn

  @origin "http://localhost:4000"
  @rp_id "localhost"
  @user_handle :binary.copy(<<7>>, 32)

  test "登録 options は設定済み RP と許可アルゴリズム・除外IDを使う" do
    excluded_id = <<1, 2, 3>>

    assert {:ok, %Wax.Challenge{} = challenge, options} =
             WebAuthn.registration_challenge("alice", @user_handle, [excluded_id])

    assert challenge.type == :attestation
    assert challenge.rp_id == @rp_id
    assert challenge.origin == @origin
    assert challenge.user_verification == "required"
    assert options.rp.id == @rp_id
    assert options.user.id == Base.url_encode64(@user_handle, padding: false)
    assert options.timeout == 120_000
    assert options.attestation == "none"
    assert options.authenticatorSelection.userVerification == "required"
    assert Enum.map(options.pubKeyCredParams, & &1.alg) == [-7, -257]

    assert options.excludeCredentials == [
             %{type: "public-key", id: Base.url_encode64(excluded_id, padding: false)}
           ]
  end

  test "認証 options は保存済み Credential の公開鍵とIDを使う" do
    {_private_key, cose_key, credential_id} = key_pair()

    credential = %Credential{
      external_id: credential_id,
      public_key: :erlang.term_to_binary(cose_key)
    }

    assert {:ok, %Wax.Challenge{} = challenge, options} =
             WebAuthn.authentication_challenge([credential])

    assert challenge.type == :authentication
    assert challenge.allow_credentials == [{credential_id, cose_key}]
    assert options.rpId == @rp_id
    assert options.userVerification == "required"
    assert options.timeout == 120_000

    assert options.allowCredentials == [
             %{type: "public-key", id: Base.url_encode64(credential_id, padding: false)}
           ]
  end

  test "Wax の attestation と assertion の実署名を検証する" do
    {private_key, cose_key, credential_id} = key_pair()

    {:ok, registration_challenge, registration_options} =
      WebAuthn.registration_challenge("alice", @user_handle)

    registration_response =
      registration_response(registration_options, cose_key, credential_id)

    assert {:ok, registered} =
             WebAuthn.verify_registration(registration_response, registration_challenge)

    assert registered.external_id == credential_id
    assert registered.sign_count == 0
    assert {:ok, ^cose_key} = WebAuthn.decode_stored_public_key(registered.public_key)

    credential = %Credential{
      external_id: credential_id,
      public_key: registered.public_key
    }

    assert {:ok, authentication_challenge, authentication_options} =
             WebAuthn.authentication_challenge([credential])

    assertion_response =
      assertion_response(
        authentication_options,
        private_key,
        credential_id,
        @user_handle
      )

    assert {:ok, assertion} =
             WebAuthn.verify_authentication(assertion_response, authentication_challenge)

    assert assertion.credential_id == credential_id
    assert assertion.user_handle == @user_handle
    assert assertion.sign_count == 1

    tampered_response =
      update_response(assertion_response, "signature", fn signature ->
        decoded_signature = Base.url_decode64!(signature, padding: false)
        invalid_signature = :binary.copy(<<0>>, byte_size(decoded_signature))
        Base.url_encode64(invalid_signature, padding: false)
      end)

    assert {:error, :authentication_failed} =
             WebAuthn.verify_authentication(tampered_response, authentication_challenge)
  end

  test "Wax は誤った Challenge・Origin・RP ID・UV flag・Credential IDを拒否する" do
    {private_key, cose_key, credential_id} = key_pair()

    credential = %Credential{
      external_id: credential_id,
      public_key: :erlang.term_to_binary(cose_key)
    }

    {:ok, challenge, options} = WebAuthn.authentication_challenge([credential])

    wrong_origin =
      assertion_response(options, private_key, credential_id, @user_handle,
        origin: "https://attacker.example"
      )

    wrong_rp_id =
      assertion_response(options, private_key, credential_id, @user_handle,
        rp_id: "attacker.example"
      )

    missing_uv =
      assertion_response(options, private_key, credential_id, @user_handle, flags: 1)

    challenge_mismatch =
      update_response(
        assertion_response(options, private_key, credential_id, @user_handle),
        "clientDataJSON",
        fn encoded ->
          raw = Base.url_decode64!(encoded, padding: false)

          client_data =
            Jason.decode!(raw) |> Map.put("challenge", encode(:crypto.strong_rand_bytes(32)))

          client_data |> Jason.encode!() |> Base.url_encode64(padding: false)
        end
      )

    credential_mismatch =
      assertion_response(options, private_key, :crypto.strong_rand_bytes(32), @user_handle)

    unknown_type =
      update_response(
        assertion_response(options, private_key, credential_id, @user_handle),
        "clientDataJSON",
        fn encoded ->
          raw = Base.url_decode64!(encoded, padding: false)
          client_data = Jason.decode!(raw) |> Map.put("type", "unknown")
          client_data |> Jason.encode!() |> Base.url_encode64(padding: false)
        end
      )

    for response <- [
          challenge_mismatch,
          wrong_origin,
          wrong_rp_id,
          missing_uv,
          credential_mismatch,
          unknown_type
        ] do
      assert {:error, :authentication_failed} =
               WebAuthn.verify_authentication(response, challenge)
    end
  end

  test "Wax は COSE RS256 公開鍵と実際の RSA 署名を検証する" do
    {private_key, cose_key, credential_id} = rsa_key_pair()

    credential = %Credential{
      external_id: credential_id,
      public_key: :erlang.term_to_binary(cose_key)
    }

    {:ok, challenge, options} = WebAuthn.authentication_challenge([credential])

    response =
      assertion_response(options, private_key, credential_id, @user_handle,
        signature_algorithm: :rsa
      )

    assert {:ok, result} = WebAuthn.verify_authentication(response, challenge)
    assert result.credential_id == credential_id
    assert result.sign_count == 1
  end

  test "登録時は rawId 不一致・crossOrigin・不正Base64URLを拒否する" do
    {_private_key, cose_key, credential_id} = key_pair()
    {:ok, challenge, options} = WebAuthn.registration_challenge("alice", @user_handle)
    response = registration_response(options, cose_key, credential_id)

    wrong_id = Map.put(response, "id", Base.url_encode64(<<9, 9>>, padding: false))
    assert {:error, :registration_failed} = WebAuthn.verify_registration(wrong_id, challenge)

    cross_origin =
      update_response(response, "clientDataJSON", fn encoded ->
        raw = Base.url_decode64!(encoded, padding: false)
        client_data = Jason.decode!(raw) |> Map.put("crossOrigin", true)
        client_data |> Jason.encode!() |> Base.url_encode64(padding: false)
      end)

    assert {:error, :registration_failed} =
             WebAuthn.verify_registration(cross_origin, challenge)

    malformed = Map.put(response, "rawId", "***")
    assert {:error, :registration_failed} = WebAuthn.verify_registration(malformed, challenge)

    invalid_attestation_object =
      update_response(response, "attestationObject", fn _encoded ->
        Base.url_encode64(<<0xF6>>, padding: false)
      end)

    assert {:error, :registration_failed} =
             WebAuthn.verify_registration(invalid_attestation_object, challenge)

    attested_id_mismatch = registration_response(options, cose_key, credential_id, <<8, 8, 8>>)

    assert {:error, :registration_failed} =
             WebAuthn.verify_registration(attested_id_mismatch, challenge)
  end

  test "保存済み公開鍵の形式とcredential ID群を検査し、署名はWaxに委譲する" do
    {private_key, cose_key, credential_id} = key_pair()
    encoded_key = :erlang.term_to_binary(cose_key)

    assert {:ok, ^cose_key} = WebAuthn.decode_stored_public_key(encoded_key)
    assert {:error, :invalid_public_key} = WebAuthn.decode_stored_public_key(<<255, 0, 1>>)
    assert {:error, :no_credentials} = WebAuthn.authentication_challenge([])

    private_key_map = Map.put(cose_key, -4, <<1>>)

    invalid_credential = %Credential{
      external_id: credential_id,
      public_key: :erlang.term_to_binary(private_key_map)
    }

    assert {:error, :no_credentials} = WebAuthn.authentication_challenge([invalid_credential])

    invalid_point =
      Map.merge(cose_key, %{-2 => :binary.copy(<<0>>, 32), -3 => :binary.copy(<<0>>, 32)})

    invalid_point_credential = %Credential{
      external_id: credential_id,
      public_key: :erlang.term_to_binary(invalid_point)
    }

    assert {:ok, challenge, options} =
             WebAuthn.authentication_challenge([invalid_point_credential])

    assertion = assertion_response(options, private_key, credential_id, @user_handle)

    assert {:error, :authentication_failed} =
             WebAuthn.verify_authentication(assertion, challenge)

    weak_rsa_key = %{
      1 => 3,
      3 => -257,
      -1 => :binary.copy(<<255>>, 128),
      -2 => <<1, 0, 1>>
    }

    weak_rsa_credential = %Credential{
      external_id: credential_id,
      public_key: :erlang.term_to_binary(weak_rsa_key)
    }

    assert {:error, :no_credentials} = WebAuthn.authentication_challenge([weak_rsa_credential])
  end

  defp key_pair do
    {public_point, private_key} = :crypto.generate_key(:ecdh, :secp256r1)
    <<4, x::binary-size(32), y::binary-size(32)>> = public_point

    cose_key = %{
      1 => 2,
      3 => -7,
      -1 => 1,
      -2 => x,
      -3 => y
    }

    {private_key, cose_key, :crypto.strong_rand_bytes(32)}
  end

  defp rsa_key_pair do
    private_key = :public_key.generate_key({:rsa, 2048, 65_537})
    modulus = private_key |> elem(2) |> :binary.encode_unsigned()
    exponent = private_key |> elem(3) |> :binary.encode_unsigned()

    cose_key = %{
      1 => 3,
      3 => -257,
      -1 => modulus,
      -2 => exponent
    }

    {private_key, cose_key, :crypto.strong_rand_bytes(32)}
  end

  defp registration_response(options, cose_key, credential_id, attested_credential_id \\ nil) do
    attested_credential_id = attested_credential_id || credential_id

    authenticator_data =
      :crypto.hash(:sha256, @rp_id) <>
        <<69, 0::unsigned-big-32, 0::128, byte_size(attested_credential_id)::unsigned-big-16>> <>
        attested_credential_id <> cose_key_to_cbor(cose_key)

    attestation_object =
      CBOR.encode(%{
        "fmt" => "none",
        "authData" => bytes(authenticator_data),
        "attStmt" => %{}
      })

    client_data = client_data("webauthn.create", options.challenge)

    %{
      "id" => encode(credential_id),
      "rawId" => encode(credential_id),
      "type" => "public-key",
      "clientExtensionResults" => %{},
      "response" => %{
        "clientDataJSON" => encode(client_data),
        "attestationObject" => encode(attestation_object)
      }
    }
  end

  defp assertion_response(options, private_key, credential_id, user_handle, opts \\ []) do
    rp_id = Keyword.get(opts, :rp_id, @rp_id)
    flags = Keyword.get(opts, :flags, 5)
    origin = Keyword.get(opts, :origin, @origin)
    authenticator_data = :crypto.hash(:sha256, rp_id) <> <<flags, 1::unsigned-big-32>>
    client_data = client_data("webauthn.get", options.challenge, origin)
    signed_data = authenticator_data <> :crypto.hash(:sha256, client_data)

    signature =
      case Keyword.get(opts, :signature_algorithm, :ecdsa) do
        :rsa -> :public_key.sign(signed_data, :sha256, private_key)
        :ecdsa -> :crypto.sign(:ecdsa, :sha256, signed_data, [private_key, :secp256r1])
      end

    %{
      "id" => encode(credential_id),
      "rawId" => encode(credential_id),
      "type" => "public-key",
      "clientExtensionResults" => %{},
      "response" => %{
        "clientDataJSON" => encode(client_data),
        "authenticatorData" => encode(authenticator_data),
        "signature" => encode(signature),
        "userHandle" => encode(user_handle)
      }
    }
  end

  defp client_data(type, challenge, origin \\ @origin) do
    Jason.encode!(%{
      "type" => type,
      "challenge" => challenge,
      "origin" => origin
    })
  end

  defp cose_key_to_cbor(cose_key) do
    cose_key
    |> Map.update!(-2, &bytes/1)
    |> Map.update!(-3, &bytes/1)
    |> CBOR.encode()
  end

  defp bytes(value), do: %CBOR.Tag{tag: :bytes, value: value}
  defp encode(value), do: Base.url_encode64(value, padding: false)

  defp update_response(response, key, transform) do
    update_in(response, ["response", key], transform)
  end
end
