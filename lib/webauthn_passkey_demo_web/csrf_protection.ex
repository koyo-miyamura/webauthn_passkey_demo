defmodule WebauthnPasskeyDemoWeb.CSRFProtection do
  @moduledoc "CSRF検証を行い、失敗を安定したHTTPエラーへ変換します。"

  import Phoenix.Controller, only: [get_format: 1, json: 2]
  import Plug.Conn

  @behaviour Plug

  @impl Plug
  def init(opts), do: Plug.CSRFProtection.init(opts)

  @impl Plug
  @doc "CSRF tokenが不正な要求を400で終了します。"
  def call(conn, opts) do
    Plug.CSRFProtection.call(conn, opts)
  rescue
    Plug.CSRFProtection.InvalidCSRFTokenError ->
      conn = put_resp_header(conn, "cache-control", "no-store")

      if get_format(conn) == "json" do
        conn
        |> put_status(:bad_request)
        |> json(%{
          error: %{
            code: "invalid_csrf",
            message: "リクエストの有効性を確認できませんでした。ページを更新してお試しください。"
          }
        })
        |> halt()
      else
        conn
        |> put_status(:bad_request)
        |> put_resp_content_type("text/plain")
        |> send_resp(400, "リクエストの有効性を確認できませんでした。ページを更新してお試しください。")
        |> halt()
      end
  end
end
