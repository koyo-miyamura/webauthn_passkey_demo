import Config

config :webauthn_passkey_demo, :session_cookie_secure, true

config :webauthn_passkey_demo, WebauthnPasskeyDemoWeb.Endpoint,
  cache_static_manifest: "priv/static/cache_manifest.json"

# 本番では HTTPS を強制し、転送された protocol header を信頼します。
config :webauthn_passkey_demo, WebauthnPasskeyDemoWeb.Endpoint,
  force_ssl: [
    rewrite_on: [:x_forwarded_proto],
    exclude: [
      hosts: ["localhost", "127.0.0.1"]
    ]
  ]

config :logger, level: :info
