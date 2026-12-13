async function requestJSON(url, body) {
  const csrfToken = document.querySelector("meta[name='csrf-token']")?.content
  if (!csrfToken) throw new Error("ページを更新して、もう一度お試しください。")

  const response = await fetch(url, {
    method: "POST",
    credentials: "same-origin",
    headers: {
      "Content-Type": "application/json",
      "Accept": "application/json",
      "x-csrf-token": csrfToken,
    },
    body: JSON.stringify(body),
  })

  const result = await response.json().catch(() => null)
  if (!response.ok) {
    throw new Error(result?.error?.message || "操作に失敗しました。もう一度お試しください。")
  }

  return result
}

function ensureSupport() {
  const supported = window.isSecureContext &&
    window.PublicKeyCredential &&
    navigator.credentials &&
    typeof PublicKeyCredential.parseCreationOptionsFromJSON === "function" &&
    typeof PublicKeyCredential.parseRequestOptionsFromJSON === "function" &&
    typeof PublicKeyCredential.prototype.toJSON === "function"

  if (!supported) {
    throw new Error("WebAuthnに対応する最新ブラウザーを使い、localhostからアクセスしてください。")
  }
}

function usernameFrom(form) {
  return form.querySelector("input[name$='[username]'], input[name='username']")?.value.trim()
}

function nicknameFrom(form) {
  return form.querySelector("input[name$='[nickname]'], input[name='nickname']")?.value.trim()
}

async function register(form) {
  ensureSupport()
  const options = await requestJSON("/registration", {username: usernameFrom(form)})
  const publicKey = PublicKeyCredential.parseCreationOptionsFromJSON(options)
  const credential = await navigator.credentials.create({publicKey})
  if (!credential) throw new Error("登録がキャンセルされました。")
  return requestJSON("/registration/callback", credential.toJSON())
}

async function login(form) {
  ensureSupport()
  const options = await requestJSON("/session", {username: usernameFrom(form)})
  const publicKey = PublicKeyCredential.parseRequestOptionsFromJSON(options)
  const credential = await navigator.credentials.get({publicKey})
  if (!credential) throw new Error("認証がキャンセルされました。")
  return requestJSON("/session/callback", credential.toJSON())
}

async function addCredential(form) {
  ensureSupport()
  const options = await requestJSON("/credentials", {nickname: nicknameFrom(form)})
  const publicKey = PublicKeyCredential.parseCreationOptionsFromJSON(options)
  const credential = await navigator.credentials.create({publicKey})
  if (!credential) throw new Error("登録がキャンセルされました。")
  return requestJSON("/credentials/callback", credential.toJSON())
}

function errorMessage(error, operation) {
  if (error?.name === "NotAllowedError") {
    return "端末での確認がキャンセルされたか、時間切れになりました。最初からやり直してください。"
  }

  if (error?.name === "InvalidStateError" && operation !== "login") {
    return "この端末には同じパスキーがすでに登録されています。"
  }

  if (error?.name === "SecurityError") {
    return "安全な接続で開いていることを確認してください。"
  }

  return error instanceof Error ? error.message : "操作に失敗しました。もう一度お試しください。"
}

function handleSubmit(form) {
  form.addEventListener("submit", async event => {
    event.preventDefault()

    const operation = form.dataset.webauthn
    const button = form.querySelector("button[type='submit']")
    const label = button?.querySelector("[data-submit-label]")
    const errorBox = form.querySelector("[data-webauthn-error]")
    const originalLabel = label?.textContent

    if (button) button.disabled = true
    if (label) label.textContent = "端末を確認しています…"
    if (errorBox) {
      errorBox.textContent = ""
      errorBox.classList.add("hidden")
    }

    try {
      const handlers = {register, login, add: addCredential}
      const handler = handlers[operation]
      if (!handler) throw new Error("この操作には対応していません。")

      const result = await handler(form)
      if (!result?.redirect_to?.startsWith("/") || result.redirect_to.startsWith("//")) {
        throw new Error("応答を確認できませんでした。ページを更新してください。")
      }

      window.location.assign(result.redirect_to)
    } catch (error) {
      if (errorBox) {
        errorBox.textContent = errorMessage(error, operation)
        errorBox.classList.remove("hidden")
      }
    } finally {
      if (button) button.disabled = false
      if (label && originalLabel) label.textContent = originalLabel
    }
  })
}

export function connectWebAuthnForms() {
  for (const form of document.querySelectorAll("form[data-webauthn]")) {
    handleSubmit(form)
  }
}
