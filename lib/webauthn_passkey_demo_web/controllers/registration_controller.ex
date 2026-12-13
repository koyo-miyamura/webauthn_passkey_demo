defmodule WebauthnPasskeyDemoWeb.RegistrationController do
  use WebauthnPasskeyDemoWeb, :controller

  alias Phoenix.Component
  alias WebauthnPasskeyDemo.Passkeys
  alias WebauthnPasskeyDemoWeb.ApiResponse

  def new(conn, _params) do
    render(conn, :new,
      form: Component.to_form(%{"username" => ""}, as: :registration),
      page_title: "パスキーを作成"
    )
  end

  def create(conn, params) do
    conn = delete_session(conn, :registration_ceremony_id)
    username = if is_map(params), do: Map.get(params, "username"), else: nil

    case Passkeys.begin_registration(username, get_session(conn, :browser_nonce)) do
      {:ok, ceremony_id, options} ->
        conn
        |> put_session(:registration_ceremony_id, ceremony_id)
        |> json(options)

      {:error, reason} ->
        registration_error(conn, reason)
    end
  end

  def callback(conn, _params) do
    ceremony_id = get_session(conn, :registration_ceremony_id)
    conn = delete_session(conn, :registration_ceremony_id)

    case Passkeys.complete_registration(
           get_session(conn, :browser_nonce),
           ceremony_id,
           conn.body_params
         ) do
      {:ok, user} ->
        conn
        |> WebauthnPasskeyDemoWeb.UserAuth.log_in_user(user)
        |> put_status(:created)
        |> ApiResponse.success(%{status: "ok", redirect_to: "/me"})

      {:error, reason} ->
        registration_error(conn, reason)
    end
  end

  defp registration_error(conn, :invalid_username) do
    ApiResponse.error(conn, :unprocessable_entity, "invalid_username", "ユーザー名の形式を確認してください。")
  end

  defp registration_error(conn, :username_unavailable) do
    ApiResponse.error(conn, :conflict, "username_unavailable", "このユーザー名はすでに使われています。")
  end

  defp registration_error(conn, :credential_conflict) do
    ApiResponse.error(conn, :conflict, "credential_conflict", "このパスキーはすでに登録されています。")
  end

  defp registration_error(conn, :temporarily_unavailable) do
    ApiResponse.error(
      conn,
      :service_unavailable,
      "temporarily_unavailable",
      "ただいま登録できません。少し待ってからお試しください。"
    )
  end

  defp registration_error(conn, :invalid_challenge) do
    ApiResponse.error(
      conn,
      :unprocessable_entity,
      "invalid_challenge",
      "登録の有効期限が切れました。最初からやり直してください。"
    )
  end

  defp registration_error(conn, _reason) do
    ApiResponse.error(
      conn,
      :unprocessable_entity,
      "registration_failed",
      "登録できませんでした。もう一度お試しください。"
    )
  end
end
