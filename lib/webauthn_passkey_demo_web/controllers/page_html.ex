defmodule WebauthnPasskeyDemoWeb.PageHTML do
  @moduledoc """
  PageController が表示するホーム画面とマイページのテンプレートを提供します。
  """
  use WebauthnPasskeyDemoWeb, :html

  embed_templates "page_html/*"
end
