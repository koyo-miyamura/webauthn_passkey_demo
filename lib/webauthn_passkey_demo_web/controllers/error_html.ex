defmodule WebauthnPasskeyDemoWeb.ErrorHTML do
  @moduledoc "HTML要求で発生したHTTPエラーの日本語メッセージを提供します。"

  use WebauthnPasskeyDemoWeb, :html

  def render("404.html", _assigns), do: "ページが見つかりません。"
  def render("403.html", _assigns), do: "この操作を実行する権限がありません。"
  def render("500.html", _assigns), do: "サーバーでエラーが発生しました。"
  def render(_template, _assigns), do: "要求を処理できませんでした。"
end
