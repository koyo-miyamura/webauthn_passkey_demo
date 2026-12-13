defmodule WebauthnPasskeyDemoWeb.ErrorHTMLTest do
  use WebauthnPasskeyDemoWeb.ConnCase, async: true

  # テスト用にrender_to_string/4を読み込みます。
  import Phoenix.Template, only: [render_to_string: 4]

  test "404.htmlを日本語で表示する" do
    assert render_to_string(WebauthnPasskeyDemoWeb.ErrorHTML, "404", "html", []) ==
             "ページが見つかりません。"
  end

  test "500.htmlに内部例外を表示しない" do
    assert render_to_string(WebauthnPasskeyDemoWeb.ErrorHTML, "500", "html", []) ==
             "サーバーでエラーが発生しました。"
  end
end
