defmodule WebauthnPasskeyDemoWeb.CredentialControllerTest do
  use WebauthnPasskeyDemoWeb.ConnCase

  alias WebauthnPasskeyDemo.Accounts
  alias WebauthnPasskeyDemo.WebAuthnFixtures

  setup %{conn: conn} do
    suffix = System.unique_integer([:positive])
    username = "credential_owner_#{suffix}"
    first_key = WebAuthnFixtures.p256_key_pair()

    {:ok, user} =
      Accounts.register_user_with_credential(
        %{username: username, webauthn_id: :crypto.strong_rand_bytes(32)},
        %{
          external_id: first_key.credential_id,
          public_key: :erlang.term_to_binary(first_key.cose_key),
          sign_count: 0,
          nickname: "Phone"
        }
      )

    browser_nonce = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)

    conn =
      init_test_session(conn, %{
        user_id: user.id,
        authenticated_at: System.system_time(:second),
        browser_nonce: browser_nonce
      })

    %{conn: conn, user: user, first_key: first_key}
  end

  test "追加、他人のCredential拒否、HTML/JSON削除と最後の1件保護", %{
    conn: conn,
    user: user,
    first_key: first_key
  } do
    page = get(conn, "/credentials")
    assert html_response(page, 200)
    assert has_element?(page.resp_body, "#credentials-title")
    csrf = csrf_token(page.resp_body)

    second_key = WebAuthnFixtures.p256_key_pair()
    add_options_response = json_post(page, "/credentials", %{nickname: "Tablet"}, csrf)
    options = json_response(add_options_response, 200)

    assert options["user"]["id"] == Base.url_encode64(user.webauthn_id, padding: false)

    assert Enum.map(options["excludeCredentials"], & &1["id"]) == [
             Base.url_encode64(first_key.credential_id, padding: false)
           ]

    attestation =
      WebAuthnFixtures.registration_response(
        %{challenge: options["challenge"]},
        second_key.cose_key,
        second_key.credential_id
      )

    added = json_post(add_options_response, "/credentials/callback", attestation, csrf)
    assert %{"status" => "ok", "redirect_to" => "/credentials"} = json_response(added, 201)
    [first_credential, second_credential] = Accounts.list_credentials(user.id)
    assert second_credential.nickname == "Tablet"

    foreign_suffix = System.unique_integer([:positive])

    {:ok, foreign_user} =
      Accounts.register_user_with_credential(
        %{
          username: "credential_foreign_#{foreign_suffix}",
          webauthn_id: :crypto.strong_rand_bytes(32)
        },
        %{
          external_id: :crypto.strong_rand_bytes(32),
          public_key: <<1>>,
          sign_count: 0,
          nickname: "Other"
        }
      )

    [foreign_credential] = Accounts.list_credentials(foreign_user.id)
    foreign_delete = json_delete(added, "/credentials/#{foreign_credential.id}", %{}, csrf)
    assert %{"error" => %{"code" => "not_found"}} = json_response(foreign_delete, 404)

    management_page = html_get(added, "/credentials")

    assert has_element?(
             management_page.resp_body,
             "#credential-delete-form-#{second_credential.id}"
           )

    html_deleted =
      html_delete(
        management_page,
        "/credentials/#{second_credential.id}",
        csrf_token(management_page.resp_body)
      )

    assert redirected_to(html_deleted, 303) == "/credentials"
    assert [^first_credential] = Accounts.list_credentials(user.id)

    third_key = WebAuthnFixtures.p256_key_pair()
    add_options = json_post(html_deleted, "/credentials", %{nickname: "Security key"}, csrf)
    third_options = json_response(add_options, 200)

    third_attestation =
      WebAuthnFixtures.registration_response(
        %{challenge: third_options["challenge"]},
        third_key.cose_key,
        third_key.credential_id
      )

    third_added = json_post(add_options, "/credentials/callback", third_attestation, csrf)
    [^first_credential, third_credential] = Accounts.list_credentials(user.id)

    deleted = json_delete(third_added, "/credentials/#{third_credential.id}", %{}, csrf)
    assert %{"status" => "ok"} = json_response(deleted, 200)
    assert [^first_credential] = Accounts.list_credentials(user.id)

    last_delete = json_delete(deleted, "/credentials/#{first_credential.id}", %{}, csrf)
    assert %{"error" => %{"code" => "last_credential"}} = json_response(last_delete, 409)
    assert [^first_credential] = Accounts.list_credentials(user.id)
  end

  test "未ログインではCredential一覧を表示できない", %{conn: conn} do
    conn = conn |> recycle() |> init_test_session(%{})
    response = conn |> put_req_header("accept", "application/json") |> get("/credentials")
    assert %{"error" => %{"code" => "unauthorized"}} = json_response(response, 401)
  end

  defp json_post(conn, path, body, csrf_token) do
    conn
    |> recycle()
    |> put_private(:plug_skip_csrf_protection, false)
    |> put_req_header("accept", "application/json")
    |> put_req_header("content-type", "application/json")
    |> put_req_header("x-csrf-token", csrf_token)
    |> post(path, Jason.encode!(body))
  end

  defp json_delete(conn, path, body, csrf_token) do
    conn
    |> recycle()
    |> put_private(:plug_skip_csrf_protection, false)
    |> put_req_header("accept", "application/json")
    |> put_req_header("content-type", "application/json")
    |> put_req_header("x-csrf-token", csrf_token)
    |> delete(path, Jason.encode!(body))
  end

  defp html_delete(conn, path, csrf_token) do
    conn
    |> recycle()
    |> put_private(:plug_skip_csrf_protection, false)
    |> put_req_header("accept", "text/html")
    |> put_req_header("content-type", "application/x-www-form-urlencoded")
    |> post(path, "_method=delete&_csrf_token=#{URI.encode_www_form(csrf_token)}")
  end

  defp html_get(conn, path) do
    conn
    |> recycle()
    |> put_req_header("accept", "text/html")
    |> get(path)
  end

  defp csrf_token(html) do
    [_, token] = Regex.run(~r/<meta name="csrf-token" content="([^"]+)"/, html)
    token
  end

  defp has_element?(html, selector) do
    html
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(selector)
    |> LazyHTML.to_tree()
    |> Enum.any?()
  end
end
