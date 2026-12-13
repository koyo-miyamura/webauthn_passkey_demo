import Config

# 全環境で実行され、リリースではコンパイル後・起動前に読み込まれる設定です。
# 環境変数による本番設定を置き、コンパイル時設定はここに書きません。

# リリースを起動するときはサーバーを明示的に有効化します。
#     PHX_SERVER=true bin/webauthn_passkey_demo start
if System.get_env("PHX_SERVER") do
  config :webauthn_passkey_demo, WebauthnPasskeyDemoWeb.Endpoint, server: true
end

config :webauthn_passkey_demo, WebauthnPasskeyDemoWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT", "4000"))]

if config_env() == :dev do
  # 対象ファイルが変更されたときにブラウザーを再読み込みします。
  config :webauthn_passkey_demo, WebauthnPasskeyDemoWeb.Endpoint,
    live_reload: [
      web_console_logger: true,
      patterns: [
        # ユーザーアップロード以外の静的ファイル
        ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)$"E,
        # Gettext翻訳ファイル
        ~r"priv/gettext/.*\.po$"E,
        # Router、Controller、LiveView、LiveComponent
        ~r"lib/webauthn_passkey_demo_web/router\.ex$"E,
        ~r"lib/webauthn_passkey_demo_web/(controllers|live|components)/.*\.(ex|heex)$"E
      ]
    ]
end

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      環境変数 DATABASE_URL が設定されていません。
      例: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :webauthn_passkey_demo, WebauthnPasskeyDemo.Repo,
    # PostgreSQL接続でTLSを使う場合はtrueを設定します。
    # ssl: true,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    # 複数コアを使う場合はpool_size単位で接続プールを追加できます。
    # pool_count: 4,
    socket_options: maybe_ipv6

  # secret_key_baseはCookieなどの署名・暗号化に使います。本番では環境変数から読み込みます。
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      環境変数 SECRET_KEY_BASE が設定されていません。
      `mix phx.gen.secret` で生成できます。
      """

  host = System.get_env("PHX_HOST") || "example.com"

  config :webauthn_passkey_demo, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :webauthn_passkey_demo, WebauthnPasskeyDemoWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # IPv6で全インターフェースにbindします。ローカルのみで使う場合はloopback addressを指定してください。
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base

  # HTTPSは本番環境のリバースプロキシで終端し、config/prod.exsでHTTPをHTTPSへ転送します。
end
