defmodule WebauthnPasskeyDemo.WebAuthnFixtures do
  @moduledoc """
  テストで実際のP-256・RSA署名とWebAuthn応答を作るfixtureを提供します。
  """

  @default_origin "http://localhost:4000"
  @default_rp_id "localhost"

  @doc "テスト用のP-256秘密鍵・COSE公開鍵・Credential IDを生成します。"
  def p256_key_pair do
    {public_point, private_key} = :crypto.generate_key(:ecdh, :secp256r1)
    <<4, x::binary-size(32), y::binary-size(32)>> = public_point

    cose_key = %{
      1 => 2,
      3 => -7,
      -1 => 1,
      -2 => x,
      -3 => y
    }

    %{private_key: private_key, cose_key: cose_key, credential_id: random_id()}
  end

  @doc "テスト用の2048-bit RSA秘密鍵・COSE公開鍵・Credential IDを生成します。"
  def rsa_key_pair do
    private_key = :public_key.generate_key({:rsa, 2048, 65_537})
    modulus = private_key |> elem(2) |> :binary.encode_unsigned()
    exponent = private_key |> elem(3) |> :binary.encode_unsigned()

    cose_key = %{
      1 => 3,
      3 => -257,
      -1 => modulus,
      -2 => exponent
    }

    %{private_key: private_key, cose_key: cose_key, credential_id: random_id()}
  end

  @doc "Wax.register が受け入れるnone attestationのレスポンスを組み立てます。"
  def registration_response(options, cose_key, credential_id, opts \\ []) do
    attested_credential_id = Keyword.get(opts, :attested_credential_id, credential_id)
    rp_id = Keyword.get(opts, :rp_id, @default_rp_id)

    authenticator_data =
      :crypto.hash(:sha256, rp_id) <>
        <<69, 0::unsigned-big-32, 0::128, byte_size(attested_credential_id)::unsigned-big-16>> <>
        attested_credential_id <> cose_key_to_cbor(cose_key)

    attestation_object =
      CBOR.encode(%{
        "fmt" => "none",
        "authData" => bytes(authenticator_data),
        "attStmt" => %{}
      })

    client_data = client_data("webauthn.create", options.challenge, opts)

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

  @doc "Wax.authenticate 用の署名済み assertion を生成します。"
  def assertion_response(options, private_key, credential_id, user_handle, opts \\ []) do
    rp_id = Keyword.get(opts, :rp_id, @default_rp_id)
    flags = Keyword.get(opts, :flags, 5)
    sign_count = Keyword.get(opts, :sign_count, 1)
    authenticator_data = :crypto.hash(:sha256, rp_id) <> <<flags, sign_count::unsigned-big-32>>
    client_data = client_data("webauthn.get", options.challenge, opts)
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
        "userHandle" => if(is_nil(user_handle), do: nil, else: encode(user_handle))
      }
    }
  end

  defp random_id, do: :crypto.strong_rand_bytes(32)

  defp client_data(type, challenge, opts) do
    Jason.encode!(%{
      "type" => type,
      "challenge" => challenge,
      "origin" => Keyword.get(opts, :origin, @default_origin)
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
end
