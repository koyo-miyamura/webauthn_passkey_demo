defmodule WebauthnPasskeyDemo.Passkeys do
  @moduledoc """
  WebAuthn Ceremony の開始・完了を調整します。

  HTTP や Cookie を扱わず、短命な Challenge、Wax 検証、Accounts の永続化をつなぎます。
  """

  alias WebauthnPasskeyDemo.Accounts
  alias WebauthnPasskeyDemo.ChallengeStore
  alias WebauthnPasskeyDemo.WebAuthn

  @doc "ユーザー名を検証し、未保存 User 用の登録optionsを発行します。"
  def begin_registration(username_input, browser_nonce) do
    with {:ok, username} <- Accounts.normalize_username(username_input),
         nil <- Accounts.get_user_by_username(username),
         user_handle <- :crypto.strong_rand_bytes(32),
         {:ok, challenge, options} <- WebAuthn.registration_challenge(username, user_handle),
         payload = %{username: username, webauthn_id: user_handle, challenge: challenge},
         {:ok, ceremony_id} <- ChallengeStore.issue(browser_nonce, :registration, payload) do
      {:ok, ceremony_id, options}
    else
      %WebauthnPasskeyDemo.Accounts.User{} -> {:error, :username_unavailable}
      {:error, :invalid_username} -> {:error, :invalid_username}
      {:error, :temporarily_unavailable} -> {:error, :temporarily_unavailable}
      {:error, _reason} -> {:error, :invalid_challenge}
      _ -> {:error, :username_unavailable}
    end
  end

  @doc "登録Challengeを一度だけ消費し、Wax検証とUser・Credentialの原子的保存を行います。"
  def complete_registration(browser_nonce, ceremony_id, response) do
    with {:ok, %{username: username, webauthn_id: user_handle, challenge: challenge}} <-
           ChallengeStore.take(browser_nonce, :registration, ceremony_id),
         {:ok, credential_attrs} <- WebAuthn.verify_registration(response, challenge),
         {:ok, user} <-
           Accounts.register_user_with_credential(
             %{username: username, webauthn_id: user_handle},
             Map.put(credential_attrs, :nickname, "Passkey")
           ) do
      {:ok, user}
    else
      {:error, reason} when reason in [:username_unavailable, :credential_conflict] ->
        {:error, reason}

      {:error, :invalid_challenge} ->
        {:error, :invalid_challenge}

      {:error, _reason} ->
        {:error, :registration_failed}

      _ ->
        {:error, :invalid_challenge}
    end
  end

  @doc "User が所有する Credential のみを許可する Username-first 認証optionsを発行します。"
  def begin_authentication(username_input, browser_nonce) do
    with {:ok, username} <- Accounts.normalize_username(username_input),
         %WebauthnPasskeyDemo.Accounts.User{} = user <- Accounts.get_user_by_username(username),
         credentials when credentials != [] <- Accounts.list_credentials(user.id),
         {:ok, challenge, options} <- WebAuthn.authentication_challenge(credentials),
         credential_snapshot =
           Enum.map(credentials, fn credential ->
             %{external_id: credential.external_id, public_key: credential.public_key}
           end),
         payload = %{user_id: user.id, challenge: challenge, credentials: credential_snapshot},
         {:ok, ceremony_id} <- ChallengeStore.issue(browser_nonce, :authentication, payload) do
      {:ok, ceremony_id, options}
    else
      {:error, :temporarily_unavailable} -> {:error, :temporarily_unavailable}
      _ -> {:error, :authentication_failed}
    end
  end

  @doc "認証Challengeを消費し、Wax署名検証・所有権・User Handle・カウンタを再確認します。"
  def complete_authentication(browser_nonce, ceremony_id, response) do
    with {:ok, payload} <-
           ChallengeStore.take(browser_nonce, :authentication, ceremony_id),
         {:ok, assertion} <- WebAuthn.verify_authentication(response, payload.challenge),
         {:ok, credential} <-
           credential_snapshot(payload.credentials, assertion.credential_id),
         {:ok, user} <-
           Accounts.complete_authentication(payload.user_id, %{
             credential_id: assertion.credential_id,
             public_key: credential.public_key,
             user_handle: assertion.user_handle,
             sign_count: assertion.sign_count
           }) do
      {:ok, user}
    else
      {:error, :invalid_challenge} -> {:error, :invalid_challenge}
      _ -> {:error, :authentication_failed}
    end
  end

  defp credential_snapshot(credentials, credential_id) when is_list(credentials) do
    case Enum.find(credentials, &(&1.external_id == credential_id)) do
      %{public_key: public_key} when is_binary(public_key) -> {:ok, %{public_key: public_key}}
      _ -> {:error, :authentication_failed}
    end
  end

  defp credential_snapshot(_credentials, _credential_id), do: {:error, :authentication_failed}
end
