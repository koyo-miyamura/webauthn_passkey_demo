defmodule WebauthnPasskeyDemo.Accounts.User do
  @moduledoc """
  パスキー認証に使う利用者と、外部に公開しない User Handle を保持します。
  """

  use Ecto.Schema
  import Ecto.Changeset

  schema "users" do
    field :username, :string
    field :webauthn_id, :binary

    has_many :credentials, WebauthnPasskeyDemo.Accounts.Credential

    timestamps(type: :utc_datetime)
  end

  @doc "User Handle をサーバー側で設定し、ユーザー名だけを検証する変更セットを作ります。"
  def changeset(user, attrs) do
    user
    |> cast(attrs, [:username])
    |> validate_required([:username, :webauthn_id])
    |> validate_format(:username, ~r/\A[a-z0-9_]{1,64}\z/)
    |> validate_webauthn_id()
    |> unique_constraint(:username, name: :users_username_index)
    |> unique_constraint(:webauthn_id, name: :users_webauthn_id_index)
    |> check_constraint(:username, name: :users_username_format)
    |> check_constraint(:webauthn_id, name: :users_webauthn_id_size)
  end

  defp validate_webauthn_id(changeset) do
    case get_field(changeset, :webauthn_id) do
      value when is_binary(value) and byte_size(value) == 32 -> changeset
      _ -> add_error(changeset, :webauthn_id, "は32バイトである必要があります")
    end
  end
end
