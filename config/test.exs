import Config

config :webauthn_passkey_demo, WebauthnPasskeyDemo.Repo,
  username: "postgres",
  password: "postgres",
  hostname: "localhost",
  database: "webauthn_passkey_demo_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

config :webauthn_passkey_demo, :webauthn,
  origin: "http://localhost:4000",
  rp_id: "localhost",
  rp_name: "Phoenix WebAuthn Passkey Demo",
  timeout: 120

config :webauthn_passkey_demo, WebauthnPasskeyDemoWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "PycIDB9Vq7fCHazGv1FXc/mvshLbwAr+EAxjAF9H9pfqh+A2c7XE60mawppECy38",
  server: false

config :logger, level: :warning
config :phoenix, :plug_init_mode, :runtime
config :phoenix_live_view, enable_expensive_runtime_checks: true

config :phoenix, sort_verified_routes_query_params: true
