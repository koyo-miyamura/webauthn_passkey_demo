import { defineConfig } from "@playwright/test"
import path from "node:path"
import { fileURLToPath } from "node:url"

const e2eDirectory = path.dirname(fileURLToPath(import.meta.url))
const projectRoot = path.resolve(e2eDirectory, "..")
const baseURL = "http://localhost:4000"

export default defineConfig({
  testDir: "./tests",
  outputDir: "./test-results",
  fullyParallel: true,
  forbidOnly: Boolean(process.env.CI),
  retries: process.env.CI ? 1 : 0,
  workers: process.env.CI ? 1 : undefined,
  timeout: 45_000,
  expect: { timeout: 8_000 },
  reporter: process.env.CI
    ? [["line"], ["html", { outputFolder: "./playwright-report", open: "never" }]]
    : "list",
  use: {
    baseURL,
    browserName: "chromium",
    headless: !process.env.E2E_HEADED,
    viewport: { width: 1280, height: 900 },
    video: ["demo", "full"].includes(process.env.E2E_RECORD_VIDEO) ? "on" : "off",
    trace: "retain-on-failure",
  },
  webServer: {
    command: "mise exec -- mix phx.server",
    cwd: projectRoot,
    url: baseURL,
    reuseExistingServer: false,
    timeout: 120_000,
    env: {
      ...process.env,
      MIX_ENV: "e2e",
      PHX_SERVER: "true",
      PORT: "4000",
    },
  },
})
