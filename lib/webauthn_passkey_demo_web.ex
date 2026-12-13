defmodule WebauthnPasskeyDemoWeb do
  @moduledoc """
  Controller、Component、ChannelなどWeb層を定義する入口です。

  次のように各モジュールから利用します。

      use WebauthnPasskeyDemoWeb, :controller
      use WebauthnPasskeyDemoWeb, :html

  以下の定義は各ControllerやComponentから実行されるため、import、use、aliasに絞ります。

  quote内に関数を定義せず、追加のmoduleを作ってここからimportしてください。
  """

  def static_paths, do: ~w(assets fonts images favicon.ico robots.txt)

  def router do
    quote do
      use Phoenix.Router, helpers: false

      # Pipelineで使う接続・Controller関数を読み込みます。
      import Plug.Conn
      import Phoenix.Controller
      import Phoenix.LiveView.Router
    end
  end

  def channel do
    quote do
      use Phoenix.Channel
    end
  end

  def controller do
    quote do
      use Phoenix.Controller, formats: [:html, :json]

      use Gettext, backend: WebauthnPasskeyDemoWeb.Gettext

      import Plug.Conn

      unquote(verified_routes())
    end
  end

  def live_view do
    quote do
      use Phoenix.LiveView

      unquote(html_helpers())
    end
  end

  def live_component do
    quote do
      use Phoenix.LiveComponent

      unquote(html_helpers())
    end
  end

  def html do
    quote do
      use Phoenix.Component

      # Controllerの便利関数を読み込みます。
      import Phoenix.Controller,
        only: [get_csrf_token: 0, view_module: 1, view_template: 1]

      # HTML描画用の共通helperを加えます。
      unquote(html_helpers())
    end
  end

  defp html_helpers do
    quote do
      # 翻訳
      use Gettext, backend: WebauthnPasskeyDemoWeb.Gettext

      # HTML escaping
      import Phoenix.HTML
      # 共通UI部品
      import WebauthnPasskeyDemoWeb.CoreComponents

      # テンプレートで使うmodule
      alias Phoenix.LiveView.JS
      alias WebauthnPasskeyDemoWeb.Layouts

      # ~p sigilでRouteを生成します。
      unquote(verified_routes())
    end
  end

  def verified_routes do
    quote do
      use Phoenix.VerifiedRoutes,
        endpoint: WebauthnPasskeyDemoWeb.Endpoint,
        router: WebauthnPasskeyDemoWeb.Router,
        statics: WebauthnPasskeyDemoWeb.static_paths()
    end
  end

  @doc """
  利用箇所に応じたController、LiveViewなどの定義を展開します。
  """
  defmacro __using__(which) when is_atom(which) do
    apply(__MODULE__, which, [])
  end
end
