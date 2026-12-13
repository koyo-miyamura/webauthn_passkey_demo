defmodule WebauthnPasskeyDemoWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :webauthn_passkey_demo

  # Sessionは署名付きCookieへ保存します。値は読めるため秘密情報を入れません。
  # 暗号化も必要な場合は:encryption_saltを設定します。
  @session_options [
    store: :cookie,
    key: "_webauthn_passkey_demo_key",
    signing_salt: "+wmTMlbJ",
    max_age: 28_800,
    http_only: true,
    same_site: "Lax",
    secure: Application.compile_env(:webauthn_passkey_demo, :session_cookie_secure, false)
  ]

  socket "/live", Phoenix.LiveView.Socket,
    websocket: [connect_info: [session: @session_options]],
    longpoll: [connect_info: [session: @session_options]]

  # priv/static内の静的ファイルをルートから配信します。
  # コード再読み込みを無効にした環境では、phx.digestで生成した圧縮ファイルを配信します。
  plug Plug.Static,
    at: "/",
    from: :webauthn_passkey_demo,
    gzip: not code_reloading?,
    only: WebauthnPasskeyDemoWeb.static_paths(),
    raise_on_missing_only: code_reloading?

  # Endpointの:code_reloader設定でコード再読み込みを有効にできます。
  if code_reloading? do
    socket "/phoenix/live_reload/socket", Phoenix.LiveReloader.Socket
    plug Phoenix.LiveReloader
    plug Phoenix.CodeReloader
    plug Phoenix.Ecto.CheckRepoStatus, otp_app: :webauthn_passkey_demo
  end

  plug Phoenix.LiveDashboard.RequestLogger,
    param_key: "request_logger",
    cookie_key: "request_logger"

  plug Plug.RequestId
  plug Plug.Telemetry, event_prefix: [:phoenix, :endpoint]

  plug WebauthnPasskeyDemoWeb.RequestParser,
    parsers: [:urlencoded, :multipart, :json],
    pass: ["*/*"],
    length: 256_000,
    json_decoder: Phoenix.json_library()

  plug Plug.MethodOverride
  plug Plug.Head
  plug Plug.Session, @session_options
  plug WebauthnPasskeyDemoWeb.Router
end
