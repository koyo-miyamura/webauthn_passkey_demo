import { spawnSync } from "node:child_process"
import path from "node:path"
import { fileURLToPath } from "node:url"

const e2eDirectory = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..")
const projectRoot = path.resolve(e2eDirectory, "..")
const databaseName = `webauthn_passkey_demo_e2e_demo_${process.pid}_${Date.now()}`
const env = {
  ...process.env,
  MIX_ENV: "e2e",
  E2E_DB_NAME: databaseName,
  E2E_DEMO_USERNAME: "miyamu",
  E2E_RECORD_VIDEO: "demo",
}

function run(command, args, cwd) {
  const result = spawnSync(command, args, { cwd, env, stdio: "inherit" })

  if (result.error) {
    process.stderr.write(`${result.error.message}\n`)
    return 1
  }

  return result.status ?? 1
}

let status = run("mise", ["exec", "--", "mix", "ecto.create", "--quiet"], projectRoot)
const databaseCreated = status === 0

if (status === 0) {
  status = run("mise", ["exec", "--", "mix", "ecto.migrate", "--quiet"], projectRoot)
}

if (status === 0) {
  status = run(
    process.execPath,
    [
      path.join(e2eDirectory, "node_modules", "@playwright", "test", "cli.js"),
      "test",
      "--grep",
      "07-demo-walkthrough",
    ],
    e2eDirectory,
  )
}

if (databaseCreated) {
  const cleanupStatus = run("mise", ["exec", "--", "mix", "ecto.drop", "--quiet"], projectRoot)
  if (status === 0) status = cleanupStatus
}

process.exitCode = status
