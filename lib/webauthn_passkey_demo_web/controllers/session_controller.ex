defmodule WebauthnPasskeyDemoWeb.SessionController do
  use WebauthnPasskeyDemoWeb, :controller

  alias Phoenix.Component
  alias WebauthnPasskeyDemo.Passkeys
  alias WebauthnPasskeyDemoWeb.{ApiResponse, JSONRequest, UserAuth}

  def new(conn, _params) do
    render(conn, :new,
      form: Component.to_form(%{"username" => ""}, as: :session),
      page_title: "パスキーでログイン"
    )
  end

  def create(conn, params) do
    conn = delete_session(conn, :authentication_ceremony_id)
    username = if is_map(params), do: Map.get(params, "username"), else: nil

    case Passkeys.begin_authentication(username, get_session(conn, :browser_nonce)) do
      {:ok, ceremony_id, options} ->
        conn
        |> put_session(:authentication_ceremony_id, ceremony_id)
        |> json(options)

      {:error, :temporarily_unavailable} ->
        ApiResponse.error(
          conn,
          :service_unavailable,
          "temporarily_unavailable",
          "ただいま認証できません。少し待ってからお試しください。"
        )

      {:error, _reason} ->
        authentication_error(conn)
    end
  end

  def callback(conn, _params) do
    ceremony_id = get_session(conn, :authentication_ceremony_id)
    conn = delete_session(conn, :authentication_ceremony_id)

    case Passkeys.complete_authentication(
           get_session(conn, :browser_nonce),
           ceremony_id,
           conn.body_params
         ) do
      {:ok, user} ->
        conn
        |> UserAuth.log_in_user(user)
        |> ApiResponse.success(%{status: "ok", redirect_to: "/me"})

      {:error, :invalid_challenge} ->
        ApiResponse.error(
          conn,
          :unprocessable_entity,
          "invalid_challenge",
          "認証の有効期限が切れました。最初からやり直してください。"
        )

      {:error, _reason} ->
        authentication_error(conn)
    end
  end

  def delete(conn, _params) do
    if get_format(conn) == "json" do
      conn = JSONRequest.call(conn, [])

      if conn.halted do
        conn
      else
        conn
        |> UserAuth.log_out_user()
        |> ApiResponse.success(%{status: "ok", redirect_to: "/"})
      end
    else
      conn
      |> UserAuth.log_out_user()
      |> put_status(:see_other)
      |> put_flash(:info, "ログアウトしました。")
      |> redirect(to: "/")
    end
  end

  defp authentication_error(conn) do
    ApiResponse.error(conn, :unauthorized, "authentication_failed", "認証できませんでした。もう一度お試しください。")
  end
end
