defmodule WebauthnPasskeyDemo.Application do
  @moduledoc "アプリケーションの監督ツリーを構成し、HTTP と ChallengeStore を起動します。"

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      WebauthnPasskeyDemoWeb.Telemetry,
      WebauthnPasskeyDemo.Repo,
      WebauthnPasskeyDemo.ChallengeStore,
      {DNSCluster,
       query: Application.get_env(:webauthn_passkey_demo, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: WebauthnPasskeyDemo.PubSub},
      WebauthnPasskeyDemoWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: WebauthnPasskeyDemo.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @doc "設定変更をPhoenix Endpointへ渡します。"
  @impl true
  def config_change(changed, _new, removed) do
    WebauthnPasskeyDemoWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
