defmodule WebauthnPasskeyDemoWeb.ErrorJSON do
  @moduledoc "JSON要求で発生したHTTPエラーを外部向けの安定した形式へ変換します。"

  def render("400.json", _assigns) do
    error("invalid_payload", "要求の形式を確認してください。")
  end

  def render("403.json", _assigns), do: error("forbidden", "この操作を実行する権限がありません。")

  def render("404.json", _assigns) do
    error("not_found", "ページまたはデータが見つかりません。")
  end

  def render("413.json", _assigns) do
    error("payload_too_large", "送信データが大きすぎます。")
  end

  def render("401.json", _assigns) do
    error("unauthorized", "ログインしてください。")
  end

  def render("500.json", _assigns) do
    error("internal_error", "サーバーでエラーが発生しました。")
  end

  def render(_template, _assigns) do
    error("request_failed", "要求を処理できませんでした。")
  end

  defp error(code, message), do: %{error: %{code: code, message: message}}
end
