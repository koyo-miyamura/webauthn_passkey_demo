defmodule WebauthnPasskeyDemoWeb.Router do
  @moduledoc "HTML画面と同一origin JSON APIのHTTP pipelineを定義します。"

  use WebauthnPasskeyDemoWeb, :router

  import WebauthnPasskeyDemoWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html", "json"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {WebauthnPasskeyDemoWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_user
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

  if Application.compile_env(:webauthn_passkey_demo, :dev_routes) do
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: WebauthnPasskeyDemoWeb.Telemetry
    end
  end
end
