defmodule WebauthnPasskeyDemoWeb.CredentialHTML do
  @moduledoc "CredentialControllerのパスキー管理画面を提供します。"

  use WebauthnPasskeyDemoWeb, :html

  embed_templates "credential_html/*"
end
