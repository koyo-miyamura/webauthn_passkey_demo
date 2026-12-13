defmodule WebauthnPasskeyDemoWeb.UserAuth do
  @moduledoc """
  Phoenix の署名付き Cookie Session を使ってログイン状態と認可を管理します。

  Cookie には User ID、認証時刻、ブラウザ nonce だけを入れます。Challenge や
  Credential の秘密ではない検証データは Cookie に格納しません。
  """

  import Phoenix.Controller,
    only: [get_format: 1, json: 2, put_flash: 3, redirect: 2]

  import Plug.Conn

  alias WebauthnPasskeyDemo.Accounts
  alias WebauthnPasskeyDemo.Accounts.User
  alias WebauthnPasskeyDemo.ChallengeStore

  @session_max_age_seconds 28_800
  @recent_auth_max_age_seconds 300

  @doc "Cookie Session の User とブラウザ nonce を読み込み、有効期限切れを消去します。"
  def fetch_current_user(conn, _opts) do
    user_id = get_session(conn, :user_id)
    authenticated_at = get_session(conn, :authenticated_at)
    browser_nonce = get_session(conn, :browser_nonce)

    case {user_id, authenticated_at} do
      {nil, nil} ->
        conn
        |> assign(:current_user, nil)
        |> assign(:authenticated_at, nil)
        |> ensure_browser_nonce()

      {id, timestamp} when is_integer(id) and id > 0 and is_integer(timestamp) ->
        case {session_current?(timestamp), Accounts.get_user(id)} do
          {true, %User{} = user} ->
            conn
            |> assign(:current_user, user)
            |> assign(:authenticated_at, timestamp)
            |> ensure_browser_nonce()

          _ ->
            reset_invalid_session(conn, browser_nonce)
        end

      _ ->
        reset_invalid_session(conn, browser_nonce)
    end
  end

  @doc "認証済み User が必要な route を制限します。"
  def require_authenticated_user(%{assigns: %{current_user: %User{}}} = conn, _opts), do: conn

  def require_authenticated_user(conn, _opts) do
    if get_format(conn) == "json" do
      conn
      |> put_status(:unauthorized)
      |> json(%{
        error: %{
          code: "unauthorized",
          message: "ログインしてください。"
        }
      })
      |> halt()
    else
      conn
      |> put_flash(:error, "このページを表示するにはログインしてください。")
      |> redirect(to: "/session/new")
      |> halt()
    end
  end

  @doc "登録・ログイン可能な未認証状態だけを許可し、既存ログインを409または/meへ送ります。"
  def require_anonymous_user(%{assigns: %{current_user: %User{}}} = conn, _opts) do
    if get_format(conn) == "json" do
      conn
      |> put_status(:conflict)
      |> json(%{
        error: %{
          code: "already_authenticated",
          message: "すでにログインしています。"
        }
      })
      |> halt()
    else
      conn
      |> redirect(to: "/me")
      |> halt()
    end
  end

  def require_anonymous_user(conn, _opts), do: conn

  @doc "直近5分以内に認証した User だけが追加・削除を実行できるようにします。"
  def require_recent_auth(
        %{assigns: %{current_user: %User{}, authenticated_at: timestamp}} = conn,
        _opts
      ) do
    if recent_auth?(timestamp) do
      conn
    else
      recent_auth_response(conn)
    end
  end

  def require_recent_auth(conn, _opts), do: recent_auth_response(conn)

  @doc "ログイン時にSession IDとCSRF tokenを更新し、新しい browser nonce を発行します。"
  def log_in_user(conn, %User{} = user) do
    clear_browser_challenges(get_session(conn, :browser_nonce))
    Plug.CSRFProtection.delete_csrf_token()

    timestamp = System.system_time(:second)
    browser_nonce = new_browser_nonce()

    conn
    |> configure_session(renew: true)
    |> clear_session()
    |> put_session(:user_id, user.id)
    |> put_session(:authenticated_at, timestamp)
    |> put_session(:browser_nonce, browser_nonce)
    |> assign(:current_user, user)
    |> assign(:authenticated_at, timestamp)
    |> assign(:browser_nonce, browser_nonce)
  end

  @doc "Challenge を消去して Cookie Session を破棄し、未認証状態にします。"
  def log_out_user(conn) do
    clear_browser_challenges(get_session(conn, :browser_nonce))
    Plug.CSRFProtection.delete_csrf_token()

    conn
    |> configure_session(drop: true)
    |> clear_session()
    |> assign(:current_user, nil)
    |> assign(:authenticated_at, nil)
    |> assign(:browser_nonce, nil)
  end

  defp ensure_browser_nonce(conn) do
    case get_session(conn, :browser_nonce) do
      nonce when is_binary(nonce) ->
        case Base.url_decode64(nonce, padding: false) do
          {:ok, <<_bytes::binary-size(32)>>} ->
            assign(conn, :browser_nonce, nonce)

          _ ->
            renew_browser_nonce(conn, nonce)
        end

      other ->
        renew_browser_nonce(conn, other)
    end
  end

  defp renew_browser_nonce(conn, old_nonce) do
    clear_browser_challenges(old_nonce)
    browser_nonce = new_browser_nonce()

    conn
    |> put_session(:browser_nonce, browser_nonce)
    |> assign(:browser_nonce, browser_nonce)
  end

  defp reset_invalid_session(conn, browser_nonce) do
    clear_browser_challenges(browser_nonce)
    Plug.CSRFProtection.delete_csrf_token()

    conn
    |> configure_session(renew: true)
    |> clear_session()
    |> assign(:current_user, nil)
    |> assign(:authenticated_at, nil)
    |> ensure_browser_nonce()
  end

  defp clear_browser_challenges(browser_nonce), do: ChallengeStore.clear(browser_nonce)

  defp new_browser_nonce do
    :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
  end

  defp session_current?(timestamp) do
    age = System.system_time(:second) - timestamp
    age >= 0 and age < @session_max_age_seconds
  end

  defp recent_auth?(timestamp) when is_integer(timestamp) do
    age = System.system_time(:second) - timestamp
    age >= 0 and age < @recent_auth_max_age_seconds
  end

  defp recent_auth?(_timestamp), do: false

  defp recent_auth_response(conn) do
    if get_format(conn) == "json" do
      conn
      |> put_status(:forbidden)
      |> json(%{
        error: %{
          code: "recent_auth_required",
          message: "Credential の追加・削除には直近5分以内の認証が必要です。ログアウト後に再ログインしてください。"
        }
      })
      |> halt()
    else
      conn
      |> put_flash(:error, "直近5分以内の認証が必要です。ログアウト後に再ログインしてください。")
      |> redirect(to: "/session/new")
      |> halt()
    end
  end
end
