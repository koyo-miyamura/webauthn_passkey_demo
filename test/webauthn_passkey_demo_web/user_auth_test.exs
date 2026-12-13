defmodule WebauthnPasskeyDemoWeb.UserAuthTest do
  use WebauthnPasskeyDemoWeb.ConnCase

  alias WebauthnPasskeyDemo.Accounts
  alias WebauthnPasskeyDemo.ChallengeStore
  alias WebauthnPasskeyDemoWeb.UserAuth

  defp browser_nonce do
    :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
  end

  defp create_user(username) do
    {:ok, user} =
      Accounts.register_user_with_credential(
        %{username: username, webauthn_id: :crypto.strong_rand_bytes(32)},
        %{
          external_id: :crypto.strong_rand_bytes(32),
          public_key: <<1, 2, 3>>,
          sign_count: 0,
          nickname: "Passkey"
        }
      )

    user
  end

  test "未ログイン要求にbrowser nonceを割り当てる", %{conn: conn} do
    conn =
      conn
      |> Plug.Test.init_test_session(%{})
      |> UserAuth.fetch_current_user([])

    assert conn.assigns.current_user == nil
    assert conn.assigns.browser_nonce == Plug.Conn.get_session(conn, :browser_nonce)

    assert {:ok, <<_bytes::binary-size(32)>>} =
             Base.url_decode64(conn.assigns.browser_nonce, padding: false)
  end

  test "ログインでSessionとbrowser nonceを更新し、古いChallengeを消去する", %{conn: conn} do
    old_nonce = browser_nonce()
    assert {:ok, ceremony_id} = ChallengeStore.issue(old_nonce, :registration, %{})
    user = %WebauthnPasskeyDemo.Accounts.User{id: 42, username: "alice"}

    conn =
      conn
      |> Plug.Test.init_test_session(%{browser_nonce: old_nonce})
      |> UserAuth.log_in_user(user)

    assert Plug.Conn.get_session(conn, :user_id) == user.id
    assert Plug.Conn.get_session(conn, :authenticated_at) == conn.assigns.authenticated_at
    assert conn.assigns.browser_nonce != old_nonce
    assert Plug.Conn.get_session(conn, :browser_nonce) == conn.assigns.browser_nonce

    assert {:error, :invalid_challenge} =
             ChallengeStore.take(old_nonce, :registration, ceremony_id)
  end

  test "Sessionの期限内はDBからUserを再取得する", %{conn: conn} do
    user = create_user("alice")
    nonce = browser_nonce()

    conn =
      Plug.Test.init_test_session(conn, %{
        user_id: user.id,
        authenticated_at: System.system_time(:second),
        browser_nonce: nonce
      })
      |> UserAuth.fetch_current_user([])

    assert conn.assigns.current_user.id == user.id
    assert conn.assigns.browser_nonce == nonce
  end

  test "期限切れSessionはChallengeを消去して未認証化する", %{conn: conn} do
    user = create_user("alice")
    old_nonce = browser_nonce()
    assert {:ok, ceremony_id} = ChallengeStore.issue(old_nonce, :authentication, %{})

    conn =
      Plug.Test.init_test_session(conn, %{
        user_id: user.id,
        authenticated_at: System.system_time(:second) - 28_801,
        browser_nonce: old_nonce
      })
      |> UserAuth.fetch_current_user([])

    assert conn.assigns.current_user == nil
    assert conn.assigns.browser_nonce != old_nonce
    assert Plug.Conn.get_session(conn, :user_id) == nil

    assert {:error, :invalid_challenge} =
             ChallengeStore.take(old_nonce, :authentication, ceremony_id)
  end

  test "未認証JSON要求は401を返す", %{conn: conn} do
    conn =
      conn
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_private(:phoenix_format, "json")
      |> UserAuth.require_authenticated_user([])

    assert conn.halted
    assert conn.status == 401
    assert Jason.decode!(conn.resp_body)["error"]["code"] == "unauthorized"
  end

  test "直近認証の5分境界を過ぎたJSON要求は403を返す" do
    user = %WebauthnPasskeyDemo.Accounts.User{id: 42, username: "alice"}

    conn =
      Plug.Test.init_test_session(Phoenix.ConnTest.build_conn(), %{})
      |> Plug.Conn.put_private(:phoenix_format, "json")
      |> Plug.Conn.assign(:current_user, user)
      |> Plug.Conn.assign(:authenticated_at, System.system_time(:second) - 300)
      |> UserAuth.require_recent_auth([])

    assert conn.halted
    assert conn.status == 403
    assert Jason.decode!(conn.resp_body)["error"]["code"] == "recent_auth_required"
  end

  test "ログアウトでSessionとChallengeを破棄する", %{conn: conn} do
    nonce = browser_nonce()
    assert {:ok, ceremony_id} = ChallengeStore.issue(nonce, :credential_add, %{})

    conn =
      Plug.Test.init_test_session(conn, %{
        user_id: 42,
        authenticated_at: System.system_time(:second),
        browser_nonce: nonce
      })
      |> UserAuth.log_out_user()

    assert Plug.Conn.get_session(conn, :user_id) == nil
    assert Plug.Conn.get_session(conn, :browser_nonce) == nil
    assert conn.assigns.current_user == nil

    assert {:error, :invalid_challenge} =
             ChallengeStore.take(nonce, :credential_add, ceremony_id)
  end
end
