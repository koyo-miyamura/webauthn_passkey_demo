defmodule WebauthnPasskeyDemo.Accounts.Credential do
  @moduledoc """
  Wax が検証した WebAuthn Credential ID・公開鍵・署名カウンタを保持します。
  """

  use Ecto.Schema
  import Ecto.Changeset

  schema "credentials" do
    field :external_id, :binary
    field :public_key, :binary
    field :sign_count, :integer
    field :nickname, :string, default: "Passkey"

    belongs_to :user, WebauthnPasskeyDemo.Accounts.User

    timestamps(type: :utc_datetime)
  end

  @doc "検証済み Credential 情報の形式と DB 制約を変更セットに反映します。"
  def changeset(credential, attrs) do
    credential
    |> cast(attrs, [:external_id, :public_key, :sign_count, :nickname])
    |> validate_required([:user_id, :external_id, :public_key, :sign_count, :nickname])
    |> validate_change(:external_id, fn :external_id, value ->
      if is_binary(value) and byte_size(value) in 1..1023 do
        []
      else
        [external_id: "は1〜1023バイトである必要があります"]
      end
    end)
    |> validate_number(:sign_count,
      greater_than_or_equal_to: 0,
      less_than_or_equal_to: 4_294_967_295
    )
    |> validate_length(:nickname, min: 1, max: 64)
    |> unique_constraint(:external_id, name: :credentials_external_id_index)
    |> foreign_key_constraint(:user_id, name: :credentials_user_id_fkey)
    |> check_constraint(:external_id, name: :credentials_external_id_size)
    |> check_constraint(:public_key, name: :credentials_public_key_not_empty)
    |> check_constraint(:sign_count, name: :credentials_sign_count_range)
    |> check_constraint(:nickname, name: :credentials_nickname_length)
  end
end
