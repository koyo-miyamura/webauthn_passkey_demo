defmodule WebauthnPasskeyDemoWeb.CredentialController do
  use WebauthnPasskeyDemoWeb, :controller

  alias WebauthnPasskeyDemo.Accounts
  alias WebauthnPasskeyDemo.Passkeys
  alias WebauthnPasskeyDemoWeb.{ApiResponse, JSONRequest}

  def index(conn, _params) do
    render(conn, :index,
      credentials: Accounts.list_credentials(conn.assigns.current_user.id),
      form: Phoenix.Component.to_form(%{"nickname" => ""}, as: :credential),
      page_title: "パスキー管理"
    )
  end

  def create(conn, params) do
    conn = delete_session(conn, :credential_add_ceremony_id)
    nickname = if is_map(params), do: Map.get(params, "nickname"), else: nil

    case Passkeys.begin_credential_add(
           conn.assigns.current_user,
           nickname,
           get_session(conn, :browser_nonce)
         ) do
      {:ok, ceremony_id, options} ->
        conn
        |> put_session(:credential_add_ceremony_id, ceremony_id)
        |> json(options)

      {:error, :temporarily_unavailable} ->
        ApiResponse.error(
          conn,
          :service_unavailable,
          "temporarily_unavailable",
          "ただいまパスキーを追加できません。少し待ってからお試しください。"
        )

      {:error, _reason} ->
        ApiResponse.error(conn, :unprocessable_entity, "invalid_payload", "名前を1〜64文字で入力してください。")
    end
  end

  def callback(conn, _params) do
    ceremony_id = get_session(conn, :credential_add_ceremony_id)
    conn = delete_session(conn, :credential_add_ceremony_id)

    case Passkeys.complete_credential_add(
           conn.assigns.current_user.id,
           get_session(conn, :browser_nonce),
           ceremony_id,
           conn.body_params
         ) do
      {:ok, _credential} ->
        conn
        |> put_status(:created)
        |> ApiResponse.success(%{status: "ok", redirect_to: "/credentials"})

      {:error, :credential_conflict} ->
        ApiResponse.error(conn, :conflict, "credential_conflict", "このパスキーはすでに登録されています。")

      {:error, :temporarily_unavailable} ->
        ApiResponse.error(
          conn,
          :service_unavailable,
          "temporarily_unavailable",
          "ただいまパスキーを追加できません。少し待ってからお試しください。"
        )

      {:error, :invalid_challenge} ->
        ApiResponse.error(
          conn,
          :unprocessable_entity,
          "invalid_challenge",
          "追加の有効期限が切れました。最初からやり直してください。"
        )

      {:error, _reason} ->
        ApiResponse.error(
          conn,
          :unprocessable_entity,
          "registration_failed",
          "パスキーを追加できませんでした。もう一度お試しください。"
        )
    end
  end

  def delete(conn, %{"id" => id}) do
    conn =
      if get_format(conn) == "json" do
        JSONRequest.call(conn, [])
      else
        conn
      end

    if conn.halted do
      conn
    else
      delete_credential(conn, id)
    end
  end

  def delete(conn, _params), do: delete_credential(conn, nil)

  defp delete_credential(conn, id) do
    case parse_id(id) do
      {:ok, credential_id} ->
        case Accounts.delete_credential(conn.assigns.current_user.id, credential_id) do
          :ok ->
            if get_format(conn) == "json" do
              ApiResponse.success(conn, %{status: "ok", redirect_to: "/credentials"})
            else
              conn
              |> put_status(:see_other)
              |> put_flash(:info, "パスキーを削除しました。")
              |> redirect(to: "/credentials")
            end

          {:error, :last_credential} ->
            delete_error(conn, :conflict, "last_credential", "最後のパスキーは削除できません。")

          {:error, :not_found} ->
            delete_error(conn, :not_found, "not_found", "パスキーが見つかりません。")
        end

      :error ->
        delete_error(conn, :not_found, "not_found", "パスキーが見つかりません。")
    end
  end

  defp delete_error(conn, status, code, message) do
    if get_format(conn) == "json" do
      ApiResponse.error(conn, status, code, message)
    else
      conn
      |> put_status(:see_other)
      |> put_flash(:error, message)
      |> redirect(to: "/credentials")
    end
  end

  defp parse_id(id) when is_binary(id) do
    case Integer.parse(id) do
      {integer, ""} when integer > 0 -> {:ok, integer}
      _ -> :error
    end
  end

  defp parse_id(_id), do: :error
end
