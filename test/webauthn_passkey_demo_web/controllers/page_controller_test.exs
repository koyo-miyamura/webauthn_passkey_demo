defmodule WebauthnPasskeyDemoWeb.PageControllerTest do
  use WebauthnPasskeyDemoWeb.ConnCase

  test "GET / は日本語のホーム画面を表示する", %{conn: conn} do
    conn = get(conn, ~p"/")
    html = html_response(conn, 200)
    document = LazyHTML.from_fragment(html)
    assert [_home_title] = document |> LazyHTML.query("#home-title") |> LazyHTML.to_tree()
    assert [] = document |> LazyHTML.query("#registration-form") |> LazyHTML.to_tree()
  end
end
