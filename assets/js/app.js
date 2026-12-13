import "phoenix_html"
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import {hooks as colocatedHooks} from "phoenix-colocated/webauthn_passkey_demo"
import topbar from "../vendor/topbar"
import {connectWebAuthnForms} from "./webauthn"

const csrfToken = document.querySelector("meta[name='csrf-token']")?.getAttribute("content") || ""
const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: {_csrf_token: csrfToken},
  hooks: {...colocatedHooks},
})

topbar.config({barColors: {0: "#4b8070"}, shadowColor: "rgba(20, 45, 48, .18)"})
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())

liveSocket.connect()
window.liveSocket = liveSocket
connectWebAuthnForms()

if (process.env.NODE_ENV === "development") {
  window.addEventListener("phx:live_reload:attached", ({detail: reloader}) => {
    reloader.enableServerLogs()

    let pressedKey
    window.addEventListener("keydown", event => pressedKey = event.key)
    window.addEventListener("keyup", _event => pressedKey = null)
    window.addEventListener("click", event => {
      if (pressedKey === "c") {
        event.preventDefault()
        event.stopImmediatePropagation()
        reloader.openEditorAtCaller(event.target)
      } else if (pressedKey === "d") {
        event.preventDefault()
        event.stopImmediatePropagation()
        reloader.openEditorAtDef(event.target)
      }
    }, true)

    window.liveReloader = reloader
  })
}
