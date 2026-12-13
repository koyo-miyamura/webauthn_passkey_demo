# Configモジュールを使ってアプリケーションと依存ライブラリを設定します。
#
# この設定は依存ライブラリの読み込み前に評価され、このプロジェクト内で使われます。

# アプリケーション全体の設定
import Config

config :webauthn_passkey_demo,
  ecto_repos: [WebauthnPasskeyDemo.Repo],
  generators: [timestamp_type: :utc_datetime]

# SQL queryのparamsにUser HandleやCredential IDが含まれるため、ログには出しません。
config :webauthn_passkey_demo, WebauthnPasskeyDemo.Repo, log: false

config :webauthn_passkey_demo, :session_cookie_secure, false

# Endpointの設定
config :webauthn_passkey_demo, WebauthnPasskeyDemoWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: WebauthnPasskeyDemoWeb.ErrorHTML, json: WebauthnPasskeyDemoWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: WebauthnPasskeyDemo.PubSub,
  live_view: [signing_salt: "hA2C8bP/"]

# LiveViewの設定
config :phoenix_live_view,
  # すべてのルート要素に付与する属性。LiveViewの開発支援に使います。
  root_tag_attribute: "phx-r"

# esbuildの設定（バージョン指定が必要）
config :esbuild,
  version: "0.25.4",
  webauthn_passkey_demo: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Tailwindの設定（バージョン指定が必要）
config :tailwind,
  version: "4.3.3",
  webauthn_passkey_demo: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Elixir Loggerの設定
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# PhoenixのJSON解析にJasonを使います。
config :phoenix, :json_library, Jason

# 環境別設定を読み込みます。上記の設定を上書きできるよう、必ずファイル末尾に置きます。
import_config "#{config_env()}.exs"
