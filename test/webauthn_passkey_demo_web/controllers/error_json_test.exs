defmodule WebauthnPasskeyDemoWeb.ErrorJSONTest do
  use WebauthnPasskeyDemoWeb.ConnCase, async: true

  test "404を安定したJSONエラーにする" do
    assert WebauthnPasskeyDemoWeb.ErrorJSON.render("404.json", %{}) == %{
             error: %{code: "not_found", message: "ページまたはデータが見つかりません。"}
           }
  end

  test "400と413を安定したpayloadエラーにする" do
    assert WebauthnPasskeyDemoWeb.ErrorJSON.render("400.json", %{}) == %{
             error: %{code: "invalid_payload", message: "要求の形式を確認してください。"}
           }

    assert WebauthnPasskeyDemoWeb.ErrorJSON.render("413.json", %{}) == %{
             error: %{code: "payload_too_large", message: "送信データが大きすぎます。"}
           }
  end

  test "403にCSRFエラーと誤認させない" do
    assert WebauthnPasskeyDemoWeb.ErrorJSON.render("403.json", %{}) == %{
             error: %{code: "forbidden", message: "この操作を実行する権限がありません。"}
           }
  end

  test "500に内部例外を含めない" do
    assert WebauthnPasskeyDemoWeb.ErrorJSON.render("500.json", %{}) ==
             %{error: %{code: "internal_error", message: "サーバーでエラーが発生しました。"}}
  end
end
