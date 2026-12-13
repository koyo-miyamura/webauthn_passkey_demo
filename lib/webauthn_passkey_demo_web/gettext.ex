defmodule WebauthnPasskeyDemoWeb.Gettext do
  @moduledoc """
  Gettext APIによる国際化を提供するbackendです。

  このbackendを`use Gettext`へ指定すると、アプリケーション内で翻訳を使えます。

      use Gettext, backend: WebauthnPasskeyDemoWeb.Gettext

      # 単数形の翻訳
      gettext("翻訳する文字列")

      # 複数形の翻訳
      ngettext("翻訳する文字列",
               "翻訳する複数形の文字列",
               3)

      # ドメインを指定した翻訳
      dgettext("errors", "翻訳するエラー文")

  詳細は[Gettextのドキュメント](https://gettext.hexdocs.pm)を参照してください。
  """
  use Gettext.Backend, otp_app: :webauthn_passkey_demo
end
