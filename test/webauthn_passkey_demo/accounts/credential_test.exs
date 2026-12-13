defmodule WebauthnPasskeyDemo.Accounts.CredentialTest do
  use ExUnit.Case, async: true

  alias Ecto.Changeset
  alias WebauthnPasskeyDemo.Accounts.Credential

  defp attrs(overrides \\ %{}) do
    Map.merge(
      %{
        "external_id" => <<1, 2, 3>>,
        "public_key" => :erlang.term_to_binary(%{-1 => 1, 3 => -7}),
        "sign_count" => 0,
        "nickname" => "Passkey"
      },
      overrides
    )
  end

  test "所有者はサーバー側で決まり、既定の表示名とカウンタを受け取る" do
    changeset =
      Credential.changeset(%Credential{user_id: 7}, attrs(%{"user_id" => 9}))

    assert changeset.valid?
    assert Changeset.get_field(changeset, :user_id) == 7
    assert Changeset.get_field(changeset, :nickname) == "Passkey"
    assert Changeset.get_field(changeset, :sign_count) == 0
  end

  test "Credential ID は1〜1023バイトに限る" do
    too_long_id = :binary.copy(<<0>>, 1024)

    changeset =
      Credential.changeset(%Credential{user_id: 7}, attrs(%{"external_id" => too_long_id}))

    refute changeset.valid?
    assert Keyword.has_key?(changeset.errors, :external_id)
  end

  test "署名カウンタと表示名の範囲を検証する" do
    invalid_counter =
      Credential.changeset(%Credential{user_id: 7}, attrs(%{"sign_count" => 4_294_967_296}))

    invalid_nickname =
      Credential.changeset(
        %Credential{user_id: 7},
        attrs(%{"nickname" => String.duplicate("a", 65)})
      )

    refute invalid_counter.valid?
    refute invalid_nickname.valid?
  end

  test "User ID は必須" do
    changeset = Credential.changeset(%Credential{}, attrs())

    refute changeset.valid?
    assert Keyword.has_key?(changeset.errors, :user_id)
  end
end
