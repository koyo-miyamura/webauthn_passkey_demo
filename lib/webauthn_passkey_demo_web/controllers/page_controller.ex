defmodule WebauthnPasskeyDemoWeb.PageController do
  use WebauthnPasskeyDemoWeb, :controller

  def home(conn, _params) do
    render(conn, :home, page_title: "パスキー認証デモ")
  end

  def me(conn, _params) do
    render(conn, :me, page_title: "マイページ")
  end
end
