import Config

config :webauthn_passkey_demo, WebauthnPasskeyDemo.Repo,
  username: "postgres",
  password: "postgres",
  hostname: "localhost",
  database: "webauthn_passkey_demo_dev",
  stacktrace: true,
  show_sensitive_data_on_connection_error: false,
  pool_size: 10

config :webauthn_passkey_demo, :webauthn,
  origin: "http://localhost:4000",
  rp_id: "localhost",
  rp_name: "Phoenix WebAuthn Passkey Demo",
  timeout: 120

config :webauthn_passkey_demo, WebauthnPasskeyDemoWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  secret_key_base: "+z7I94lkPFUd/bQ/xWreGOihCAzi+sOKNUoh4skrAttGvG9sQ1ol7W163gT70ZBr",
  watchers: [
    esbuild:
      {Esbuild, :install_and_run, [:webauthn_passkey_demo, ~w(--sourcemap=inline --watch)]},
    tailwind: {Tailwind, :install_and_run, [:webauthn_passkey_demo, ~w(--watch)]}
  ]

config :webauthn_passkey_demo, dev_routes: true
config :logger, :default_formatter, format: "[$level] $message\n"
config :phoenix, :stacktrace_depth, 20
config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  debug_heex_annotations: true,
  debug_attributes: true,
  enable_expensive_runtime_checks: true
