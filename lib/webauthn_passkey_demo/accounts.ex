defmodule WebauthnPasskeyDemo.Accounts do
  @moduledoc """
  User と Credential の永続化、所有権、競合制御を担当します。

  更新系は User 行を先にロックし、Credential 行を後から扱います。この順序により、
  認証中の削除や複数 Credential の同時削除で所有権と件数の判定が競合しません。
  """

  import Ecto.Query

  alias Ecto.Changeset
  alias Ecto.Multi
  alias WebauthnPasskeyDemo.Accounts.{Credential, User}
  alias WebauthnPasskeyDemo.Repo

  @max_sign_count 4_294_967_295
  @username_pattern ~r/\A[a-z0-9_]{1,64}\z/

  @doc "入力を前後空白除去・小文字化し、ASCII username の形式を検証します。"
  def normalize_username(input) when is_binary(input) do
    if String.valid?(input) do
      normalized = input |> String.trim() |> String.downcase()

      if Regex.match?(@username_pattern, normalized) do
        {:ok, normalized}
      else
        {:error, :invalid_username}
      end
    else
      {:error, :invalid_username}
    end
  end

  def normalize_username(_input), do: {:error, :invalid_username}

  @doc "整数の内部 ID に一致する User を返し、不正な ID や不存在は `nil` にします。"
  def get_user(id) when is_integer(id) and id > 0, do: Repo.get(User, id)
  def get_user(_id), do: nil

  @doc "username を正規化して検索し、不正入力や不存在は `nil` にします。"
  def get_user_by_username(username) do
    with {:ok, normalized} <- normalize_username(username) do
      Repo.get_by(User, username: normalized)
    else
      _ -> nil
    end
  end

  @doc "User が所有する Credential を登録日時・内部 ID の昇順で返します。"
  def list_credentials(user_id) when is_integer(user_id) and user_id > 0 do
    from(credential in Credential,
      where: credential.user_id == ^user_id,
      order_by: [asc: credential.inserted_at, asc: credential.id]
    )
    |> Repo.all()
  end

  def list_credentials(_user_id), do: []

  @doc "User と最初の Credential を同じ transaction で保存します。"
  def register_user_with_credential(user_attrs, credential_attrs)
      when is_map(user_attrs) and is_map(credential_attrs) do
    with {:ok, username} <- normalize_username(Map.get(user_attrs, :username)),
         :ok <- username_available(username) do
      user_changeset =
        User.changeset(
          %User{webauthn_id: Map.get(user_attrs, :webauthn_id)},
          %{username: username}
        )

      multi =
        Multi.new()
        |> Multi.insert(:user, user_changeset)
        |> Multi.insert(:credential, fn %{user: user} ->
          Credential.changeset(%Credential{user_id: user.id}, credential_attrs)
        end)

      case Repo.transaction(multi) do
        {:ok, %{user: user}} ->
          {:ok, user}

        {:error, :user, %Changeset{} = changeset, _changes} ->
          {:error, registration_user_error(changeset)}

        {:error, :credential, %Changeset{} = changeset, _changes} ->
          {:error, registration_credential_error(changeset)}
      end
    end
  end

  def register_user_with_credential(_user_attrs, _credential_attrs),
    do: {:error, :invalid_registration}

  @doc "ロックした User に検証済み Credential を追加します。"
  def add_credential(user_id, attrs) when is_integer(user_id) and user_id > 0 and is_map(attrs) do
    transaction_result =
      Repo.transaction(fn ->
        case lock_user(user_id) do
          nil ->
            Repo.rollback(:not_found)

          user ->
            changeset = Credential.changeset(%Credential{user_id: user.id}, attrs)

            case Repo.insert(changeset) do
              {:ok, credential} -> credential
              {:error, changeset} -> Repo.rollback(credential_error(changeset))
            end
        end
      end)

    case transaction_result do
      {:ok, credential} -> {:ok, credential}
      {:error, reason} -> {:error, reason}
    end
  end

  def add_credential(_user_id, _attrs), do: {:error, :invalid_credential}

  @doc """
  認証済み assertion の User Handle・Credential 所有権・公開鍵・署名カウンタを再確認します。

  `assertion` は `:credential_id`（生の Credential ID）、`:public_key`（開始時に取得した
  ETF バイナリ）、`:user_handle`（`nil` または User Handle）、`:sign_count` を持つ map です。
  """
  def complete_authentication(user_id, assertion)
      when is_integer(user_id) and user_id > 0 and is_map(assertion) do
    credential_id = Map.get(assertion, :credential_id)
    public_key = Map.get(assertion, :public_key)
    user_handle = Map.get(assertion, :user_handle)
    sign_count = Map.get(assertion, :sign_count)

    Repo.transaction(fn ->
      case lock_user(user_id) do
        nil ->
          Repo.rollback(:authentication_failed)

        user ->
          complete_locked_authentication(user, credential_id, public_key, user_handle, sign_count)
      end
    end)
    |> case do
      {:ok, user} -> {:ok, user}
      {:error, _reason} -> {:error, :authentication_failed}
    end
  end

  def complete_authentication(_user_id, _assertion), do: {:error, :authentication_failed}

  @doc "所有者・Credential 一覧をロックし、最後の1件を残して Credential を削除します。"
  def delete_credential(user_id, internal_id)
      when is_integer(user_id) and user_id > 0 and is_integer(internal_id) and internal_id > 0 do
    Repo.transaction(fn ->
      case lock_user(user_id) do
        nil ->
          Repo.rollback(:not_found)

        user ->
          credentials = lock_credentials(user.id)

          case Enum.find(credentials, &(&1.id == internal_id)) do
            nil ->
              Repo.rollback(:not_found)

            _credential when length(credentials) == 1 ->
              Repo.rollback(:last_credential)

            credential ->
              case Repo.delete(credential) do
                {:ok, _deleted} -> :ok
                {:error, changeset} -> Repo.rollback(changeset)
              end
          end
      end
    end)
    |> case do
      {:ok, :ok} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  def delete_credential(_user_id, _internal_id), do: {:error, :not_found}

  defp username_available(username) do
    if Repo.exists?(from user in User, where: user.username == ^username) do
      {:error, :username_unavailable}
    else
      :ok
    end
  end

  defp registration_user_error(changeset) do
    cond do
      unique_constraint_error?(changeset, :username) -> :username_unavailable
      unique_constraint_error?(changeset, :webauthn_id) -> :invalid_user_handle
      true -> changeset
    end
  end

  defp registration_credential_error(changeset), do: credential_error(changeset)

  defp credential_error(changeset) do
    if unique_constraint_error?(changeset, :external_id) do
      :credential_conflict
    else
      changeset
    end
  end

  defp unique_constraint_error?(changeset, field) do
    case Keyword.get(changeset.errors, field) do
      {_message, opts} -> Keyword.get(opts, :constraint) == :unique
      nil -> false
    end
  end

  defp lock_user(user_id) do
    Repo.one(from user in User, where: user.id == ^user_id, lock: "FOR UPDATE")
  end

  defp lock_credentials(user_id) do
    from(credential in Credential,
      where: credential.user_id == ^user_id,
      order_by: [asc: credential.id],
      lock: "FOR UPDATE"
    )
    |> Repo.all()
  end

  defp complete_locked_authentication(user, credential_id, public_key, user_handle, sign_count) do
    credential =
      if is_binary(credential_id) do
        Repo.one(
          from credential in Credential,
            where: credential.user_id == ^user.id and credential.external_id == ^credential_id,
            lock: "FOR UPDATE"
        )
      end

    with %Credential{} = credential <- credential,
         true <- is_binary(public_key) and credential.public_key == public_key,
         true <- is_nil(user_handle) or user_handle == user.webauthn_id,
         {:ok, next_sign_count} <- next_sign_count(credential.sign_count, sign_count),
         :ok <- persist_sign_count(credential, next_sign_count) do
      user
    else
      _ -> Repo.rollback(:authentication_failed)
    end
  end

  defp next_sign_count(old_count, new_count)
       when is_integer(new_count) and new_count >= 0 and new_count <= @max_sign_count do
    cond do
      old_count == 0 and new_count == 0 -> {:ok, 0}
      old_count == 0 and new_count > 0 -> {:ok, new_count}
      new_count > old_count -> {:ok, new_count}
      true -> {:error, :non_increasing_counter}
    end
  end

  defp next_sign_count(_old_count, _new_count), do: {:error, :invalid_counter}

  defp persist_sign_count(%Credential{sign_count: sign_count}, sign_count), do: :ok

  defp persist_sign_count(credential, sign_count) do
    credential
    |> Changeset.change(sign_count: sign_count)
    |> Repo.update()
    |> case do
      {:ok, _credential} -> :ok
      {:error, _changeset} -> {:error, :invalid_counter}
    end
  end
end
