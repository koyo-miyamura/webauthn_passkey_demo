defmodule WebauthnPasskeyDemoWeb.JSONRequest do
  @moduledoc "JSON API の Accept と Content-Type を検証するPlugです。"

  import Phoenix.Controller, only: [json: 2]
  import Plug.Conn

  @behaviour Plug

  @impl Plug
  def init(opts), do: opts

  @doc "application/jsonを明示しないAPI要求を400で終了します。"
  @impl Plug
  def call(conn, _opts) do
    if accepts_json?(conn) and json_content_type?(conn) do
      conn
    else
      conn
      |> put_status(:bad_request)
      |> json(%{
        error: %{
          code: "invalid_payload",
          message: "JSON形式の要求を送信してください。"
        }
      })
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

        String.downcase(String.trim(media_type)) == "application/json" and
          accepts_quality?(quality)
      end)
    end)
  end

  defp json_content_type?(conn) do
    case get_req_header(conn, "content-type") do
      [content_type | _rest] ->
        content_type
        |> String.split(";", parts: 2)
        |> hd()
        |> String.trim()
        |> String.downcase() == "application/json"

      _ ->
        false
    end
  end

  defp accepts_quality?(nil), do: true

  defp accepts_quality?(value) do
    case Float.parse(value) do
      {quality, ""} -> quality > 0 and quality <= 1
      _ -> false
    end
  end
end
