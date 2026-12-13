defmodule WebauthnPasskeyDemoWeb.RequestParser do
  @moduledoc "HTTP bodyの解析失敗を外部向けの安定した応答へ変換します。"

  import Phoenix.Controller, only: [json: 2]
  import Plug.Conn

  @behaviour Plug

  @impl Plug
  def init(opts), do: Plug.Parsers.init(opts)

  @impl Plug
  @doc "本文サイズ超過を413、不正形式を400に変換して終了します。"
  def call(conn, opts) do
    Plug.Parsers.call(conn, opts)
  rescue
    Plug.Parsers.RequestTooLargeError ->
      error_response(conn, 413, "payload_too_large", "送信データが大きすぎます。")

    _error in [
      Plug.Parsers.ParseError,
      Plug.Parsers.UnsupportedMediaTypeError,
      Plug.Parsers.BadEncodingError,
      Plug.BadRequestError
    ] ->
      error_response(conn, 400, "invalid_payload", "要求の形式を確認してください。")
  end

  defp error_response(conn, status, code, message) do
    conn = put_resp_header(conn, "cache-control", "no-store")

    if accepts_json?(conn) do
      conn
      |> put_status(status)
      |> json(%{error: %{code: code, message: message}})
      |> halt()
    else
      conn
      |> put_status(status)
      |> put_resp_content_type("text/plain")
      |> send_resp(status_code(status), message)
      |> halt()
    end
  end

  defp accepts_json?(conn) do
    conn
    |> get_req_header("accept")
    |> Enum.any?(fn header ->
      header
      |> String.split(",")
      |> Enum.any?(fn media_range ->
        [media_type | parameters] = String.split(media_range, ";")

        quality =
          Enum.find_value(parameters, fn parameter ->
            case String.split(String.trim(parameter), "=", parts: 2) do
              [name, value] ->
                if String.downcase(name) == "q", do: String.trim(value), else: nil

              _ ->
                nil
            end
          end)

        quality_allowed? =
          case quality && Float.parse(quality) do
            {value, ""} -> value > 0
            nil -> true
            _ -> false
          end

        String.downcase(String.trim(media_type)) == "application/json" and quality_allowed?
      end)
    end)
  end

  defp status_code(status), do: status
end
