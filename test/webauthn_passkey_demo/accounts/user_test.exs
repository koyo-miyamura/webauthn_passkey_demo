defmodule WebauthnPasskeyDemo.Accounts.UserTest do
  use ExUnit.Case, async: true

  alias Ecto.Changeset
  alias WebauthnPasskeyDemo.Accounts.User

  @user_handle <<0::256>>

  test "ユーザー名とサーバー生成 User Handle を保持する" do
    changeset =
      User.changeset(%User{webauthn_id: @user_handle}, %{
        "username" => "alice",
        "webauthn_id" => "クライアントからの値"
      })

    assert changeset.valid?
    assert Changeset.get_field(changeset, :username) == "alice"
    assert Changeset.get_field(changeset, :webauthn_id) == @user_handle
  end

  test "保存前のユーザー名は小文字 ASCII 64 文字以内に限る" do
    invalid_usernames = ["Alice", "white space", "日本語", String.duplicate("a", 65)]

    for username <- invalid_usernames do
      changeset = User.changeset(%User{webauthn_id: @user_handle}, %{"username" => username})
      refute changeset.valid?
    end
  end

  test "User Handle は32バイトに限る" do
    changeset = User.changeset(%User{webauthn_id: <<1>>}, %{"username" => "alice"})

    refute changeset.valid?
    assert Keyword.has_key?(changeset.errors, :webauthn_id)
  end
end
