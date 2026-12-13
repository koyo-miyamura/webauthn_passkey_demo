defmodule WebauthnPasskeyDemoWeb.SessionHTML do
  @moduledoc "ログインページを描画するテンプレートを提供します。"

  use WebauthnPasskeyDemoWeb, :html

  embed_templates "session_html/*"
end
