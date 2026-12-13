defmodule WebauthnPasskeyDemo.PasskeysRegistrationTest do
  use WebauthnPasskeyDemo.DataCase

  alias WebauthnPasskeyDemo.Accounts
  alias WebauthnPasskeyDemo.Accounts.{Credential, User}
  alias WebauthnPasskeyDemo.ChallengeStore
  alias WebauthnPasskeyDemo.Passkeys
  alias WebauthnPasskeyDemo.WebAuthn
  alias WebauthnPasskeyDemo.WebAuthnFixtures

  setup do
    browser_nonce = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
    on_exit(fn -> ChallengeStore.clear(browser_nonce) end)
    %{browser_nonce: browser_nonce}
  end

  test "登録開始時はUserを保存せず、成功時に実attestationを検証して原子的に登録する", %{
    browser_nonce: browser_nonce
  } do
    %{cose_key: cose_key, credential_id: credential_id} = WebAuthnFixtures.p256_key_pair()

    assert {:ok, ceremony_id, options} = Passkeys.begin_registration(" Alice ", browser_nonce)
    assert options.user.name == "alice"
    assert byte_size(Base.url_decode64!(options.user.id, padding: false)) == 32
    assert Repo.aggregate(User, :count, :id) == 0
    assert Repo.aggregate(Credential, :count, :id) == 0

    response = WebAuthnFixtures.registration_response(options, cose_key, credential_id)

    assert {:ok, user} = Passkeys.complete_registration(browser_nonce, ceremony_id, response)
    assert user.username == "alice"
    assert byte_size(user.webauthn_id) == 32
    assert {:ok, stored_handle} = Base.url_decode64(options.user.id, padding: false)
    assert user.webauthn_id == stored_handle

    assert [%Credential{} = credential] = Accounts.list_credentials(user.id)
    assert credential.external_id == credential_id
    assert credential.sign_count == 0
    assert credential.nickname == "Passkey"
    assert {:ok, ^cose_key} = WebAuthn.decode_stored_public_key(credential.public_key)

    assert {:error, :invalid_challenge} =
             Passkeys.complete_registration(browser_nonce, ceremony_id, response)
  end

  test "不正な完了応答はChallengeを消費し、DBにUserを残さない", %{
    browser_nonce: browser_nonce
  } do
    assert {:ok, ceremony_id, _options} = Passkeys.begin_registration("alice", browser_nonce)

    assert {:error, :registration_failed} =
             Passkeys.complete_registration(browser_nonce, ceremony_id, %{})

    assert {:error, :invalid_challenge} =
             Passkeys.complete_registration(browser_nonce, ceremony_id, %{})

    assert Repo.aggregate(User, :count, :id) == 0
    assert Repo.aggregate(Credential, :count, :id) == 0
  end

  test "usernameを正規化し、形式不正と既存利用者を拒否する", %{
    browser_nonce: browser_nonce
  } do
    assert {:error, :invalid_username} = Passkeys.begin_registration("bad name", browser_nonce)
    assert {:error, :invalid_username} = Passkeys.begin_registration("", browser_nonce)

    assert {:ok, _user} =
             Accounts.register_user_with_credential(
               %{username: "alice", webauthn_id: :crypto.strong_rand_bytes(32)},
               %{external_id: <<1>>, public_key: <<1>>, sign_count: 0, nickname: "Passkey"}
             )

    assert {:error, :username_unavailable} =
             Passkeys.begin_registration(" Alice ", browser_nonce)

    assert Repo.aggregate(User, :count, :id) == 1
  end

  test "Credential ID競合は登録全体をrollbackする", %{browser_nonce: browser_nonce} do
    shared_credential_id = :crypto.strong_rand_bytes(32)

    assert {:ok, _owner} =
             Accounts.register_user_with_credential(
               %{username: "owner", webauthn_id: :crypto.strong_rand_bytes(32)},
               %{
                 external_id: shared_credential_id,
                 public_key: <<1>>,
                 sign_count: 0,
                 nickname: "Passkey"
               }
             )

    %{cose_key: cose_key} = WebAuthnFixtures.p256_key_pair()
    assert {:ok, ceremony_id, options} = Passkeys.begin_registration("new_user", browser_nonce)
    response = WebAuthnFixtures.registration_response(options, cose_key, shared_credential_id)

    assert {:error, :credential_conflict} =
             Passkeys.complete_registration(browser_nonce, ceremony_id, response)

    assert Accounts.get_user_by_username("new_user") == nil
    assert Repo.aggregate(User, :count, :id) == 1
    assert Repo.aggregate(Credential, :count, :id) == 1
  end

  test "別ブラウザのnonceではChallengeを消費せず、正しいブラウザだけが完了できる", %{
    browser_nonce: browser_nonce
  } do
    %{cose_key: cose_key, credential_id: credential_id} = WebAuthnFixtures.p256_key_pair()
    other_nonce = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)

    assert {:ok, ceremony_id, options} = Passkeys.begin_registration("alice", browser_nonce)
    response = WebAuthnFixtures.registration_response(options, cose_key, credential_id)

    assert {:error, :invalid_challenge} =
             Passkeys.complete_registration(other_nonce, ceremony_id, response)

    assert {:ok, %User{username: "alice"}} =
             Passkeys.complete_registration(browser_nonce, ceremony_id, response)
  end

  test "Credential追加では既存User Handleを使い、除外一覧とnicknameを保存する", %{
    browser_nonce: browser_nonce
  } do
    first_key = WebAuthnFixtures.p256_key_pair()
    added_key = WebAuthnFixtures.p256_key_pair()
    user_handle = :crypto.strong_rand_bytes(32)

    assert {:ok, user} =
             Accounts.register_user_with_credential(
               %{username: "alice", webauthn_id: user_handle},
               %{
                 external_id: first_key.credential_id,
                 public_key: :erlang.term_to_binary(first_key.cose_key),
                 sign_count: 0,
                 nickname: "Phone"
               }
             )

    assert {:ok, ceremony_id, options} =
             Passkeys.begin_credential_add(user, "  MacBook  ", browser_nonce)

    assert options.user.id == Base.url_encode64(user_handle, padding: false)
    assert options.user.name == "alice"

    assert Enum.map(options.excludeCredentials, & &1.id) == [
             Base.url_encode64(first_key.credential_id, padding: false)
           ]

    response =
      WebAuthnFixtures.registration_response(
        options,
        added_key.cose_key,
        added_key.credential_id
      )

    assert {:ok, credential} =
             Passkeys.complete_credential_add(user.id, browser_nonce, ceremony_id, response)

    assert credential.user_id == user.id
    assert credential.nickname == "MacBook"
    assert credential.external_id == added_key.credential_id
    assert length(Accounts.list_credentials(user.id)) == 2

    assert {:error, :invalid_challenge} =
             Passkeys.complete_credential_add(user.id, browser_nonce, ceremony_id, response)
  end

  test "明示的な空nicknameと異なるUserの追加callbackを拒否する", %{
    browser_nonce: browser_nonce
  } do
    key = WebAuthnFixtures.p256_key_pair()
    user_handle = :crypto.strong_rand_bytes(32)

    assert {:ok, user} =
             Accounts.register_user_with_credential(
               %{username: "alice", webauthn_id: user_handle},
               %{
                 external_id: key.credential_id,
                 public_key: :erlang.term_to_binary(key.cose_key),
                 sign_count: 0,
                 nickname: "Phone"
               }
             )

    assert {:error, :invalid_payload} =
             Passkeys.begin_credential_add(user, "   ", browser_nonce)

    assert {:ok, ceremony_id, options} =
             Passkeys.begin_credential_add(user, "Tablet", browser_nonce)

    response =
      WebAuthnFixtures.registration_response(
        options,
        key.cose_key,
        :crypto.strong_rand_bytes(32)
      )

    assert {:error, :invalid_challenge} =
             Passkeys.complete_credential_add(user.id + 100, browser_nonce, ceremony_id, response)

    assert [_only_credential] = Accounts.list_credentials(user.id)
  end
end
