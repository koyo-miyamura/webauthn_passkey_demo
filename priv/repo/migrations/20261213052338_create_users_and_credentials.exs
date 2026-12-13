defmodule WebauthnPasskeyDemo.Repo.Migrations.CreateUsersAndCredentials do
  use Ecto.Migration

  def change do
    create table(:users) do
      add :username, :string, null: false
      add :webauthn_id, :binary, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:users, [:username], name: :users_username_index)
    create unique_index(:users, [:webauthn_id], name: :users_webauthn_id_index)
    create constraint(:users, :users_username_format, check: "username ~ '^[a-z0-9_]{1,64}$'")
    create constraint(:users, :users_webauthn_id_size, check: "octet_length(webauthn_id) = 32")

    create table(:credentials) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :external_id, :binary, null: false
      add :public_key, :binary, null: false
      add :sign_count, :bigint, null: false, default: 0
      add :nickname, :string, null: false, default: "Passkey"

      timestamps(type: :utc_datetime)
    end

    create index(:credentials, [:user_id], name: :credentials_user_id_index)
    create unique_index(:credentials, [:external_id], name: :credentials_external_id_index)

    create constraint(:credentials, :credentials_external_id_size,
             check: "octet_length(external_id) BETWEEN 1 AND 1023"
           )

    create constraint(:credentials, :credentials_public_key_not_empty,
             check: "octet_length(public_key) > 0"
           )

    create constraint(:credentials, :credentials_sign_count_range,
             check: "sign_count BETWEEN 0 AND 4294967295"
           )

    create constraint(:credentials, :credentials_nickname_length,
             check: "char_length(nickname) BETWEEN 1 AND 64"
           )
  end
end
