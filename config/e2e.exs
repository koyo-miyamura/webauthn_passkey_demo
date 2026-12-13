import Config

import_config "test.exs"

config :webauthn_passkey_demo, WebauthnPasskeyDemo.Repo,
  username: System.get_env("E2E_DB_USERNAME", "postgres"),
  password: System.get_env("E2E_DB_PASSWORD", "postgres"),
  hostname: System.get_env("E2E_DB_HOST", "localhost"),
  database: System.get_env("E2E_DB_NAME", "webauthn_passkey_demo_e2e"),
  pool: DBConnection.ConnectionPool,
  pool_size: 10
