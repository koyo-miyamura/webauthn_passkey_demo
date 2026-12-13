defmodule WebauthnPasskeyDemo.PasskeysAuthenticationTest do
  use WebauthnPasskeyDemo.DataCase

  alias WebauthnPasskeyDemo.Accounts
  alias WebauthnPasskeyDemo.Accounts.{Credential, User}
  alias WebauthnPasskeyDemo.ChallengeStore
  alias WebauthnPasskeyDemo.Passkeys
  alias WebauthnPasskeyDemo.WebAuthnFixtures

  setup do
    browser_nonce = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
    on_exit(fn -> ChallengeStore.clear(browser_nonce) end)
    %{browser_nonce: browser_nonce}
  end

  test "正しいassertionはUser Handleがnullでも認証し、カウンタを更新する", %{
    browser_nonce: browser_nonce
  } do
    key_pair = WebAuthnFixtures.p256_key_pair()
    {user, user_handle} = create_user("alice", [key_pair])

    assert {:ok, ceremony_id, options} = Passkeys.begin_authentication(" ALICE ", browser_nonce)
    assert options.userVerification == "required"
    assert length(options.allowCredentials) == 1

    response =
      WebAuthnFixtures.assertion_response(
        options,
        key_pair.private_key,
        key_pair.credential_id,
        nil
      )

    assert {:ok, authenticated_user} =
             Passkeys.complete_authentication(browser_nonce, ceremony_id, response)

    assert authenticated_user.id == user.id
    [credential] = Accounts.list_credentials(user.id)
    assert credential.sign_count == 1

    assert {:error, :invalid_challenge} =
             Passkeys.complete_authentication(browser_nonce, ceremony_id, response)

    assert {:ok, next_ceremony_id, next_options} =
             Passkeys.begin_authentication("alice", browser_nonce)

    response_with_handle =
      WebAuthnFixtures.assertion_response(
        next_options,
        key_pair.private_key,
        key_pair.credential_id,
        user_handle,
        sign_count: 2
      )

    assert {:ok, ^authenticated_user} =
             Passkeys.complete_authentication(
               browser_nonce,
               next_ceremony_id,
               response_with_handle
             )

    assert [%Credential{sign_count: 2}] = Accounts.list_credentials(user.id)
  end

  test "誤署名と別User Handleを拒否し、失敗時にカウンタを更新しない", %{
    browser_nonce: browser_nonce
  } do
    key_pair = WebAuthnFixtures.p256_key_pair()
    {user, _user_handle} = create_user("alice", [key_pair])

    assert {:ok, ceremony_id, options} = Passkeys.begin_authentication("alice", browser_nonce)

    valid_response =
      WebAuthnFixtures.assertion_response(
        options,
        key_pair.private_key,
        key_pair.credential_id,
        :crypto.strong_rand_bytes(32)
      )

    wrong_signature =
      update_in(valid_response, ["response", "signature"], fn signature ->
        signature <> "invalid"
      end)

    assert {:error, :authentication_failed} =
             Passkeys.complete_authentication(browser_nonce, ceremony_id, wrong_signature)

    assert [%Credential{sign_count: 0}] = Accounts.list_credentials(user.id)

    assert {:ok, next_ceremony_id, next_options} =
             Passkeys.begin_authentication("alice", browser_nonce)

    wrong_handle_response =
      WebAuthnFixtures.assertion_response(
        next_options,
        key_pair.private_key,
        key_pair.credential_id,
        :crypto.strong_rand_bytes(32)
      )

    assert {:error, :authentication_failed} =
             Passkeys.complete_authentication(
               browser_nonce,
               next_ceremony_id,
               wrong_handle_response
             )

    assert [%Credential{sign_count: 0}] = Accounts.list_credentials(user.id)
  end

  test "未知User・不正username・CredentialがないUserを認証しない", %{
    browser_nonce: browser_nonce
  } do
    assert {:error, :authentication_failed} =
             Passkeys.begin_authentication("missing", browser_nonce)

    assert {:error, :authentication_failed} =
             Passkeys.begin_authentication("bad name", browser_nonce)

    empty_user = %User{webauthn_id: :crypto.strong_rand_bytes(32)}

    assert {:ok, _empty_user} =
             empty_user |> User.changeset(%{username: "empty"}) |> Repo.insert()

    assert {:error, :authentication_failed} =
             Passkeys.begin_authentication("empty", browser_nonce)
  end

  test "別UserのCredentialをUser-first Challengeで使用できない", %{browser_nonce: browser_nonce} do
    alice_key = WebAuthnFixtures.p256_key_pair()
    {_alice, _alice_handle} = create_user("alice", [alice_key])
    bob_key = WebAuthnFixtures.p256_key_pair()
    {_bob, bob_handle} = create_user("bob", [bob_key])

    assert {:ok, ceremony_id, options} = Passkeys.begin_authentication("alice", browser_nonce)

    response =
      WebAuthnFixtures.assertion_response(
        options,
        bob_key.private_key,
        bob_key.credential_id,
        bob_handle
      )

    assert {:error, :authentication_failed} =
             Passkeys.complete_authentication(browser_nonce, ceremony_id, response)
  end

  test "Challenge発行後にCredentialが削除されると署名検証後も認証を拒否する", %{
    browser_nonce: browser_nonce
  } do
    first_key = WebAuthnFixtures.p256_key_pair()
    second_key = WebAuthnFixtures.p256_key_pair()
    {user, user_handle} = create_user("alice", [first_key, second_key])

    assert {:ok, ceremony_id, options} = Passkeys.begin_authentication("alice", browser_nonce)

    response =
      WebAuthnFixtures.assertion_response(
        options,
        first_key.private_key,
        first_key.credential_id,
        user_handle
      )

    [first_credential | _rest] = Accounts.list_credentials(user.id)
    assert :ok = Accounts.delete_credential(user.id, first_credential.id)

    assert {:error, :authentication_failed} =
             Passkeys.complete_authentication(browser_nonce, ceremony_id, response)

    assert [%Credential{external_id: second_id}] = Accounts.list_credentials(user.id)
    assert second_id == second_key.credential_id
  end

  defp create_user(username, [first_key | rest]) do
    user_handle = :crypto.strong_rand_bytes(32)

    assert {:ok, user} =
             Accounts.register_user_with_credential(
               %{username: username, webauthn_id: user_handle},
               credential_attrs(first_key)
             )

    Enum.each(rest, fn key_pair ->
      assert {:ok, _credential} = Accounts.add_credential(user.id, credential_attrs(key_pair))
    end)

    {user, user_handle}
  end

  defp credential_attrs(key_pair) do
    %{
      external_id: key_pair.credential_id,
      public_key: :erlang.term_to_binary(key_pair.cose_key),
      sign_count: 0,
      nickname: "Passkey"
    }
  end
end
