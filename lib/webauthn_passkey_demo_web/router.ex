defmodule WebauthnPasskeyDemoWeb.Router do
  @moduledoc "HTML画面と同一origin JSON APIのHTTP pipelineを定義します。"

  use WebauthnPasskeyDemoWeb, :router

  import WebauthnPasskeyDemoWeb.UserAuth

  @doc "認証関連画面とAPIをブラウザ・中間キャッシュへ保存させません。"
  def put_no_store(conn, _opts), do: Plug.Conn.put_resp_header(conn, "cache-control", "no-store")

  pipeline :browser do
    plug :accepts, ["html", "json"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {WebauthnPasskeyDemoWeb.Layouts, :root}
    plug WebauthnPasskeyDemoWeb.CSRFProtection
    plug :put_secure_browser_headers
    plug :fetch_current_user
    plug :put_no_store
  end

  pipeline :anonymous_only do
    plug :require_anonymous_user
  end

  pipeline :json_api do
    plug WebauthnPasskeyDemoWeb.JSONRequest
  end

  pipeline :authenticated do
    plug :require_authenticated_user
  end

  pipeline :recent_auth do
    plug :require_recent_auth
  end

  scope "/", WebauthnPasskeyDemoWeb do
    pipe_through :browser

    get "/", PageController, :home
  end

  scope "/", WebauthnPasskeyDemoWeb do
    pipe_through [:browser, :anonymous_only]

    get "/registration/new", RegistrationController, :new
    get "/session/new", SessionController, :new
  end

  scope "/", WebauthnPasskeyDemoWeb do
    pipe_through [:browser, :json_api, :anonymous_only]

    post "/registration", RegistrationController, :create
    post "/registration/callback", RegistrationController, :callback
    post "/session", SessionController, :create
    post "/session/callback", SessionController, :callback
  end

  scope "/", WebauthnPasskeyDemoWeb do
    pipe_through [:browser, :authenticated]

    get "/me", PageController, :me
    get "/credentials", CredentialController, :index
    delete "/session", SessionController, :delete
  end

  scope "/", WebauthnPasskeyDemoWeb do
    pipe_through [:browser, :authenticated, :recent_auth]

    post "/credentials", CredentialController, :create
    post "/credentials/callback", CredentialController, :callback
    delete "/credentials/:id", CredentialController, :delete
  end

  if Application.compile_env(:webauthn_passkey_demo, :dev_routes) do
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: WebauthnPasskeyDemoWeb.Telemetry
    end
  end
end
