defmodule WebauthnPasskeyDemo.AccountsTest do
  use WebauthnPasskeyDemo.DataCase

  alias WebauthnPasskeyDemo.Accounts
  alias WebauthnPasskeyDemo.Accounts.{Credential, User}

  @public_key <<1, 2, 3>>

  defp registration_attrs(username, external_id, sign_count) do
    {
      %{username: username, webauthn_id: :crypto.strong_rand_bytes(32)},
      %{
        external_id: external_id,
        public_key: @public_key,
        sign_count: sign_count,
        nickname: "Passkey"
      }
    }
  end

  defp register(username, external_id, sign_count \\ 0) do
    {user_attrs, credential_attrs} = registration_attrs(username, external_id, sign_count)
    Accounts.register_user_with_credential(user_attrs, credential_attrs)
  end

  defp assertion(credential_id, sign_count, attrs \\ %{}) do
    Map.merge(
      %{
        credential_id: credential_id,
        public_key: @public_key,
        user_handle: nil,
        sign_count: sign_count
      },
      attrs
    )
  end

  test "username を正規化し、不正型と形式を拒否する" do
    assert Accounts.normalize_username("  Alice_9  ") == {:ok, "alice_9"}
    assert Accounts.normalize_username("a b") == {:error, :invalid_username}
    assert Accounts.normalize_username(String.duplicate("a", 65)) == {:error, :invalid_username}
    assert Accounts.normalize_username(1) == {:error, :invalid_username}
    assert Accounts.normalize_username(<<255>>) == {:error, :invalid_username}
  end

  test "重複 username と Credential ID を拒否し、登録 transaction を巻き戻す" do
    assert {:ok, user} = register(" Alice ", <<1, 1, 1>>)
    assert user.username == "alice"
    assert {:error, :username_unavailable} = register("ALICE", <<2, 2, 2>>)
    assert {:error, :credential_conflict} = register("bob", <<1, 1, 1>>)
    assert Accounts.get_user_by_username("bob") == nil
    assert Repo.aggregate(User, :count, :id) == 1
    assert Repo.aggregate(Credential, :count, :id) == 1
  end

  test "User 取得とCredential一覧は不正なIDを安全に扱う" do
    assert {:ok, user} = register("alice", <<1, 1, 1>>)
    assert Accounts.get_user(user.id).id == user.id
    assert Accounts.get_user_by_username(" Alice ").id == user.id
    assert Accounts.get_user(-1) == nil
    assert Accounts.get_user("1") == nil
    assert Accounts.get_user_by_username("bad name") == nil
    assert Accounts.list_credentials(user.id) |> Enum.map(& &1.external_id) == [<<1, 1, 1>>]
    assert Accounts.list_credentials("1") == []
  end

  test "credential追加と削除は所有者に限定し、最後の1件を保護する" do
    assert {:ok, user} = register("alice", <<1, 1, 1>>)

    assert {:ok, second} =
             Accounts.add_credential(user.id, %{
               external_id: <<2, 2, 2>>,
               public_key: @public_key,
               sign_count: 0,
               nickname: "Tablet"
             })

    assert second.user_id == user.id
    assert {:error, :not_found} = Accounts.delete_credential(user.id + 1, second.id)
    assert :ok = Accounts.delete_credential(user.id, second.id)

    [remaining] = Accounts.list_credentials(user.id)
    assert {:error, :last_credential} = Accounts.delete_credential(user.id, remaining.id)
    assert Accounts.list_credentials(user.id) == [remaining]
  end

  test "認証時に User Handle と公開鍵を照合し、失敗時はカウンタを変更しない" do
    assert {:ok, user} = register("alice", <<1, 1, 1>>)
    [credential] = Accounts.list_credentials(user.id)

    assert {:error, :authentication_failed} =
             Accounts.complete_authentication(
               user.id,
               assertion(credential.external_id, 1, %{user_handle: <<9, 9>>})
             )

    assert {:error, :authentication_failed} =
             Accounts.complete_authentication(
               user.id,
               assertion(credential.external_id, 1, %{public_key: <<9>>})
             )

    assert {:ok, authenticated_user} =
             Accounts.complete_authentication(
               user.id,
               assertion(credential.external_id, 1, %{user_handle: user.webauthn_id})
             )

    assert authenticated_user.id == user.id
    assert Repo.get!(Credential, credential.id).sign_count == 1
  end

  test "署名カウンタの増加規則を適用し、失敗値を保存しない" do
    cases = [
      {0, 0, :ok},
      {0, 1, :ok},
      {1, 2, :ok},
      {5, 5, :error},
      {5, 3, :error},
      {5, 0, :error}
    ]

    for {{old_count, new_count, outcome}, index} <- Enum.with_index(cases, 1) do
      credential_id = <<index>>
      assert {:ok, user} = register("user#{index}", credential_id, old_count)

      [credential] = Accounts.list_credentials(user.id)
      result = Accounts.complete_authentication(user.id, assertion(credential_id, new_count))

      case outcome do
        :ok ->
          assert {:ok, _user} = result
          assert Repo.get!(Credential, credential.id).sign_count == new_count

        :error ->
          assert {:error, :authentication_failed} = result
          assert Repo.get!(Credential, credential.id).sign_count == old_count
      end
    end
  end

  test "別UserのCredentialと不正カウンタでは認証しない" do
    assert {:ok, alice} = register("alice", <<1, 1, 1>>)
    assert {:ok, bob} = register("bob", <<2, 2, 2>>)
    [bob_credential] = Accounts.list_credentials(bob.id)

    assert {:error, :authentication_failed} =
             Accounts.complete_authentication(
               alice.id,
               assertion(bob_credential.external_id, 1)
             )

    assert {:error, :authentication_failed} =
             Accounts.complete_authentication(
               bob.id,
               assertion(bob_credential.external_id, 4_294_967_296)
             )

    assert Repo.get!(Credential, bob_credential.id).sign_count == 0
  end
end
