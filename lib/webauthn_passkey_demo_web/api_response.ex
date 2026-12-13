defmodule WebauthnPasskeyDemoWeb.ApiResponse do
  @moduledoc "認証JSON APIの成功・失敗レスポンス形式を統一します。"

  import Phoenix.Controller, only: [json: 2]
  import Plug.Conn, only: [put_status: 2]

  @doc "共通形式の成功JSONを返します。"
  def success(conn, body), do: json(conn, body)

  @doc "内部例外を含めず、安定したエラーコードと日本語メッセージを返します。"
  def error(conn, status, code, message) do
    conn
    |> put_status(status)
    |> json(%{error: %{code: code, message: message}})
  end
end
