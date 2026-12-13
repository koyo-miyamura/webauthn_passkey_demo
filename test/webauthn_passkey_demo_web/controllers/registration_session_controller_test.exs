defmodule WebauthnPasskeyDemoWeb.RegistrationSessionControllerTest do
  use WebauthnPasskeyDemoWeb.ConnCase

  alias WebauthnPasskeyDemo.Accounts
  alias WebauthnPasskeyDemo.WebAuthnFixtures

  test "登録、ログアウト、パスキー認証で画面間を移動できる", %{conn: conn} do
    registration_page = get(conn, "/registration/new")
    assert html_response(registration_page, 200)
    assert has_element?(registration_page.resp_body, "#registration-form")
    assert get_resp_header(registration_page, "cache-control") == ["no-store"]
    csrf_token = csrf_token(registration_page.resp_body)

    %{private_key: private_key, cose_key: cose_key, credential_id: credential_id} =
      WebAuthnFixtures.p256_key_pair()

    options_response =
      json_post(registration_page, "/registration", %{username: "alice"}, csrf_token)

    options = json_response(options_response, 200)

    registration =
      WebAuthnFixtures.registration_response(
        %{challenge: options["challenge"]},
        cose_key,
        credential_id
      )

    registered = json_post(options_response, "/registration/callback", registration, csrf_token)
    assert %{"status" => "ok", "redirect_to" => "/me"} = json_response(registered, 201)
    assert get_session(registered, :user_id)

    user = Accounts.get_user_by_username("alice")
    assert [_credential] = Accounts.list_credentials(user.id)

    dashboard = html_get(registered, "/me")
    assert html_response(dashboard, 200)
    assert element_text(dashboard.resp_body, "#current-username") == "alice"
    csrf = csrf_token(dashboard.resp_body)

    logged_out = json_delete(dashboard, "/session", %{}, csrf)
    assert %{"status" => "ok", "redirect_to" => "/"} = json_response(logged_out, 200)
    assert get_session(logged_out, :user_id) == nil

    login_page = html_get(logged_out, "/session/new")
    assert html_response(login_page, 200)
    assert has_element?(login_page.resp_body, "#session-form")
    login_token = csrf_token(login_page.resp_body)

    authentication_options_response =
      json_post(login_page, "/session", %{username: "alice"}, login_token)

    authentication_options = json_response(authentication_options_response, 200)

    assertion =
      WebAuthnFixtures.assertion_response(
        %{challenge: authentication_options["challenge"]},
        private_key,
        credential_id,
        user.webauthn_id
      )

    authenticated =
      json_post(
        authentication_options_response,
        "/session/callback",
        assertion,
        login_token
      )

    assert %{"status" => "ok", "redirect_to" => "/me"} = json_response(authenticated, 200)
    assert get_session(authenticated, :user_id) == user.id

    final_dashboard = html_get(authenticated, "/me")
    assert html_response(final_dashboard, 200)
    assert element_text(final_dashboard.resp_body, "#current-username") == "alice"
    assert has_element?(final_dashboard.resp_body, "#logout-form")

    html_logged_out =
      final_dashboard
      |> recycle()
      |> put_private(:plug_skip_csrf_protection, false)
      |> put_req_header("accept", "text/html")
      |> put_req_header("content-type", "application/x-www-form-urlencoded")
      |> post(
        "/session",
        "_method=delete&_csrf_token=#{URI.encode_www_form(csrf_token(final_dashboard.resp_body))}"
      )

    assert redirected_to(html_logged_out, 303) == "/"
    assert get_session(html_logged_out, :user_id) == nil
  end

  test "JSON API は明示的なAcceptとContent-Typeを要求する", %{conn: conn} do
    page = get(conn, "/registration/new")
    token = csrf_token(page.resp_body)

    response =
      page
      |> recycle()
      |> put_private(:plug_skip_csrf_protection, false)
      |> put_req_header("content-type", "application/json")
      |> put_req_header("x-csrf-token", token)
      |> post("/registration", Jason.encode!(%{username: "alice"}))

    assert %{"error" => %{"code" => "invalid_payload"}} = json_response(response, 400)
  end

  test "JSON API は CSRF token がない要求を拒否する", %{conn: conn} do
    page = get(conn, "/registration/new")

    response =
      page
      |> recycle()
      |> put_private(:plug_skip_csrf_protection, false)
      |> put_req_header("accept", "application/json")
      |> put_req_header("content-type", "application/json")
      |> post("/registration", Jason.encode!(%{username: "alice"}))

    assert %{"error" => %{"code" => "invalid_csrf"}} = json_response(response, 400)
    assert get_resp_header(response, "cache-control") == ["no-store"]
  end

  test "不正JSONは400、body上限超過は413で制御する", %{conn: conn} do
    malformed =
      conn
      |> put_req_header("accept", "application/json")
      |> put_req_header("content-type", "application/json")
      |> post("/registration", "{")

    assert %{"error" => %{"code" => "invalid_payload"}} = json_response(malformed, 400)

    oversized_body = Jason.encode!(%{username: String.duplicate("a", 256_100)})

    oversized =
      conn
      |> put_req_header("accept", "application/json")
      |> put_req_header("content-type", "application/json")
      |> post("/registration", oversized_body)

    assert %{"error" => %{"code" => "payload_too_large"}} = json_response(oversized, 413)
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

  defp element_text(html, selector) do
    html
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(selector)
    |> LazyHTML.text()
    |> String.trim()
  end
end
