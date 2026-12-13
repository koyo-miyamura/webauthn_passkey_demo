defmodule WebauthnPasskeyDemo.Repo do
  use Ecto.Repo,
    otp_app: :webauthn_passkey_demo,
    adapter: Ecto.Adapters.Postgres
end
