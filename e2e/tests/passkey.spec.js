import { test as base, expect } from "@playwright/test"
import { mkdir } from "node:fs/promises"
import path from "node:path"
import { fileURLToPath } from "node:url"

const e2eDirectory = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..")
const videosDirectory = path.join(e2eDirectory, "artifacts", "videos")

const test = base.extend({
  virtualAuthenticator: async ({ page }, use) => {
    const cdp = await page.context().newCDPSession(page)
    await cdp.send("WebAuthn.enable", { enableUI: false })

    const { authenticatorId } = await cdp.send("WebAuthn.addVirtualAuthenticator", {
      options: {
        protocol: "ctap2",
        transport: "internal",
        hasResidentKey: true,
        hasUserVerification: true,
        isUserVerified: true,
        automaticPresenceSimulation: true,
      },
    })

    try {
      await use({ cdp, authenticatorId })
    } finally {
      await cdp.send("WebAuthn.disable").catch(() => {})
      await cdp.detach().catch(() => {})
    }
  },
})

test.beforeEach(async ({ page }) => {
  await page.addInitScript(() => {
    const installPointer = () => {
      const style = document.createElement("style")
      style.textContent = `
        *, *::before, *::after { cursor: none !important; }
        #playwright-pointer {
          position: fixed;
          top: 0;
          left: 0;
          z-index: 2147483647;
          width: 24px;
          height: 24px;
          opacity: 0;
          pointer-events: none;
          transform: translate3d(-100px, -100px, 0);
          transition: opacity 100ms ease-out;
        }
        #playwright-pointer::before {
          position: absolute;
          inset: 0;
          border: 2px solid #d75f3d;
          border-radius: 50%;
          background: radial-gradient(circle, #d75f3d 0 3px, transparent 3.5px);
          box-shadow: 0 1px 6px #142b2a66, 0 0 0 2px #fff;
          content: "";
        }
        #playwright-pointer::after {
          position: absolute;
          inset: -6px;
          border: 2px solid #d75f3dcc;
          border-radius: 50%;
          content: "";
          opacity: 0;
        }
        #playwright-pointer.is-clicking::after {
          animation: playwright-click-pulse 600ms ease-out forwards;
        }
        #playwright-demo-caption {
          position: fixed;
          top: 64px;
          left: 50%;
          z-index: 2147483646;
          max-width: min(820px, calc(100vw - 40px));
          padding: 12px 20px;
          transform: translateX(-50%);
          border: 1px solid #ffffff66;
          border-radius: 14px;
          background: #173c3cf2;
          box-shadow: 0 8px 26px #142b2a33;
          color: #fff;
          font: 600 20px/1.45 system-ui, sans-serif;
          text-align: center;
          opacity: 0;
          pointer-events: none;
          transition: opacity 180ms ease-out;
        }
        #playwright-demo-caption.is-visible { opacity: 1; }
        @keyframes playwright-click-pulse {
          from { opacity: .95; transform: scale(.45); }
          to { opacity: 0; transform: scale(1.8); }
        }
      `

      const pointer = document.createElement("div")
      pointer.id = "playwright-pointer"
      const caption = document.createElement("div")
      caption.id = "playwright-demo-caption"
      caption.setAttribute("aria-hidden", "true")
      document.documentElement.append(style, pointer, caption)

      window.setPlaywrightDemoCaption = text => {
        caption.textContent = text
        caption.classList.add("is-visible")
      }

      document.addEventListener(
        "mousemove",
        event => {
          pointer.style.transform = `translate3d(${event.clientX}px, ${event.clientY}px, 0) translate(-50%, -50%)`
          pointer.style.opacity = "1"
        },
        true,
      )

      document.addEventListener(
        "mousedown",
        () => {
          pointer.classList.remove("is-clicking")
          void pointer.offsetWidth
          pointer.classList.add("is-clicking")
          setTimeout(() => pointer.classList.remove("is-clicking"), 650)
        },
        true,
      )
    }

    if (document.readyState === "loading") {
      document.addEventListener("DOMContentLoaded", installPointer, { once: true })
    } else {
      installPointer()
    }
  })
})

test.afterEach(async ({ page }, testInfo) => {
  const videoMode = process.env.E2E_RECORD_VIDEO
  if (!["demo", "full"].includes(videoMode) || testInfo.status === "skipped") return

  const video = page.video()
  if (!video) return

  if (!page.isClosed()) await page.close()

  const caseName = testInfo.title.match(/^\d+-[a-z0-9-]+/i)?.[0] ?? "e2e-case"
  const retrySuffix = testInfo.retry > 0 ? `-retry-${testInfo.retry}` : ""
  const outputDirectory = videoMode === "full" ? path.join(videosDirectory, "full-run") : videosDirectory
  await mkdir(outputDirectory, { recursive: true })
  await video.saveAs(path.join(outputDirectory, `${caseName}${retrySuffix}.webm`))
})

function newUsername() {
  return `e2e_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`
}

async function registerUser(page, username) {
  await page.goto("/registration/new")
  await page.getByLabel("ユーザー名").fill(username)
  await page.getByRole("button", { name: "登録を実行" }).click()
  await expect(page).toHaveURL(/\/me$/)
  await expect(page.locator("#current-username")).toHaveText(username)
}

async function logOut(page) {
  await page.getByRole("button", { name: "ログアウト" }).click()
  await expect(page).toHaveURL("http://localhost:4000/")
  await expect(page.getByRole("link", { name: "登録", exact: true })).toBeVisible()
}

async function logIn(page, username) {
  await page.goto("/session/new")
  await page.getByLabel("ユーザー名").fill(username)
  await page.getByRole("button", { name: "パスキーでログイン" }).click()
  await expect(page).toHaveURL(/\/me$/)
  await expect(page.locator("#current-username")).toHaveText(username)
}

async function clickForDemo(page, locator) {
  await locator.hover()
  await page.waitForTimeout(1_500)
  await locator.click()
}

async function showDemoCaption(page, text) {
  await page.evaluate(caption => window.setPlaywrightDemoCaption(caption), text)
  await expect(page.locator("#playwright-demo-caption")).toHaveText(text)
}

async function credentials(cdp, authenticatorId) {
  const result = await cdp.send("WebAuthn.getCredentials", { authenticatorId })
  return result.credentials
}

test("01-registration-success 新規登録", async ({ page, virtualAuthenticator }) => {
  const username = newUsername()
  await registerUser(page, username)

  const storedCredentials = await credentials(
    virtualAuthenticator.cdp,
    virtualAuthenticator.authenticatorId,
  )
  expect(storedCredentials).toHaveLength(1)
  expect(storedCredentials[0].rpId).toBe("localhost")
})

test("02-passkey-login パスキーでログイン", async ({ page, context, virtualAuthenticator }) => {
  const username = newUsername()
  await registerUser(page, username)
  await context.clearCookies()
  await logIn(page, username)

  expect(
    await credentials(virtualAuthenticator.cdp, virtualAuthenticator.authenticatorId),
  ).toHaveLength(1)
})

test("03-logout-relogin ログアウト後に再ログイン", async ({ page, virtualAuthenticator }) => {
  const username = newUsername()
  await registerUser(page, username)
  await logOut(page)
  await logIn(page, username)
})

test("04-unregistered-credential 未登録パスキーは認証できない", async ({
  page,
  virtualAuthenticator,
}) => {
  const username = newUsername()
  await registerUser(page, username)
  await logOut(page)

  await virtualAuthenticator.cdp.send("WebAuthn.clearCredentials", {
    authenticatorId: virtualAuthenticator.authenticatorId,
  })

  await page.goto("/session/new")
  await page.getByLabel("ユーザー名").fill(username)
  await page.getByRole("button", { name: "パスキーでログイン" }).click()

  await expect(page.locator("[data-webauthn-error]")).toContainText(
    "端末での確認がキャンセルされたか、時間切れになりました。",
  )
  await expect(page).toHaveURL(/\/session\/new$/)
})

test("05-user-cancel ユーザーによる認証キャンセル", async () => {
  test.skip(
    true,
    "Chromium CDP Virtual Authenticatorに明示的な取消操作がなく、要求を保留できてもNotAllowedErrorを発生させられないため",
  )
})

test("06-server-rejects-signature 不正な署名の認証失敗を表示する", async ({
  page,
  virtualAuthenticator,
}) => {
  const firstUsername = newUsername()
  await registerUser(page, firstUsername)
  const [firstCredential] = await credentials(
    virtualAuthenticator.cdp,
    virtualAuthenticator.authenticatorId,
  )
  await logOut(page)

  const secondUsername = newUsername()
  await registerUser(page, secondUsername)
  const allCredentials = await credentials(
    virtualAuthenticator.cdp,
    virtualAuthenticator.authenticatorId,
  )
  const otherCredential = allCredentials.find(
    credential => credential.credentialId !== firstCredential.credentialId,
  )
  expect(otherCredential?.privateKey).toBeTruthy()

  await virtualAuthenticator.cdp.send("WebAuthn.clearCredentials", {
    authenticatorId: virtualAuthenticator.authenticatorId,
  })
  await virtualAuthenticator.cdp.send("WebAuthn.addCredential", {
    authenticatorId: virtualAuthenticator.authenticatorId,
    credential: {
      credentialId: firstCredential.credentialId,
      isResidentCredential: firstCredential.isResidentCredential,
      rpId: firstCredential.rpId,
      privateKey: otherCredential.privateKey,
      signCount: firstCredential.signCount,
      userHandle: firstCredential.userHandle,
    },
  })
  await logOut(page)

  await page.goto("/session/new")
  await page.getByLabel("ユーザー名").fill(firstUsername)
  await page.getByRole("button", { name: "パスキーでログイン" }).click()

  await expect(page.locator("[data-webauthn-error]")).toContainText(
    "認証できませんでした。もう一度お試しください。",
  )
  await expect(page).toHaveURL(/\/session\/new$/)
})

test("07-demo-walkthrough 登録からログアウト・再ログイン", async ({
  page,
  virtualAuthenticator,
}) => {
  const username = process.env.E2E_DEMO_USERNAME ?? newUsername()

  await page.goto("/")
  await expect(page.locator("#playwright-pointer")).toHaveCount(1)
  await showDemoCaption(page, "1 / 9　トップページから登録を始めます")
  await page.waitForTimeout(2_000)
  await clickForDemo(page, page.getByRole("link", { name: "登録を試す", exact: true }))
  await expect(page).toHaveURL(/\/registration\/new$/)
  await showDemoCaption(page, "2 / 9　登録するユーザー名を入力します")
  await page.waitForTimeout(2_000)

  await page.getByLabel("ユーザー名").fill(username)
  await showDemoCaption(page, "3 / 9　パスキーを登録します")
  await clickForDemo(page, page.getByRole("button", { name: "登録を実行" }))
  await expect(page).toHaveURL(/\/me$/)
  await expect(page.locator("#current-username")).toHaveText(username)
  expect(
    await credentials(virtualAuthenticator.cdp, virtualAuthenticator.authenticatorId),
  ).toHaveLength(1)
  await showDemoCaption(page, "4 / 9　パスキーの登録が完了しました")
  await page.waitForTimeout(3_000)

  await showDemoCaption(page, "5 / 9　ログアウトします")
  await clickForDemo(page, page.getByRole("button", { name: "ログアウト" }))
  await expect(page).toHaveURL("http://localhost:4000/")
  await showDemoCaption(page, "6 / 9　認証画面を開きます")
  await page.waitForTimeout(2_000)

  await clickForDemo(page, page.getByRole("link", { name: "認証を試す", exact: true }))
  await expect(page).toHaveURL(/\/session\/new$/)
  await showDemoCaption(page, "7 / 9　登録したユーザー名を入力します")
  await page.waitForTimeout(2_000)
  await page.getByLabel("ユーザー名").fill(username)
  await showDemoCaption(page, "8 / 9　パスキーで本人確認します")
  await clickForDemo(page, page.getByRole("button", { name: "パスキーでログイン" }))
  await expect(page).toHaveURL(/\/me$/)
  await expect(page.locator("#current-username")).toHaveText(username)
  await showDemoCaption(page, "9 / 9　パスキーでログインできました")
  await page.waitForTimeout(3_000)
})
