// If you want to use Phoenix channels, run `mix help phx.gen.channel`
// to get started and then uncomment the line below.
// import "./user_socket.js"

// You can include dependencies in two ways.
//
// The simplest option is to put them in assets/vendor and
// import them using relative paths:
//
//     import "../vendor/some-package.js"
//
// Alternatively, you can `npm install some-package --prefix assets` and import
// them using a path starting with the package name:
//
//     import "some-package"
//
// If you have dependencies that try to import CSS, esbuild will generate a separate `app.css` file.
// To load it, simply add a second `<link>` to your `root.html.heex` file.

// Confirmations ([data-confirm]) drawn in the page. The Tauri shell's
// webview (wry on macOS) has no window.confirm dialog: confirm() returns
// false at once, so buttons with data-confirm did nothing there
// (2026-12-11). This capture-phase listener runs before phoenix_html's, asks
// in a <dialog>, and on Confirm replays the click with the attribute removed
// for that one click.
function askConfirm(message) {
  return new Promise(resolve => {
    const dialog = document.createElement("dialog")
    dialog.className = "modal"
    dialog.innerHTML = `
      <div class="modal-box p-4">
        <p class="text-sm whitespace-pre-line"></p>
        <div class="modal-action mt-3">
          <button type="button" class="btn btn-sm" data-answer="no">Cancel</button>
          <button type="button" class="btn btn-sm btn-primary" data-answer="yes">Confirm</button>
        </div>
      </div>`
    dialog.querySelector("p").textContent = message
    let answer = false
    dialog.addEventListener("click", e => {
      const b = e.target.closest("[data-answer]")
      if (b) { answer = b.dataset.answer === "yes"; dialog.close() }
    })
    dialog.addEventListener("close", () => { dialog.remove(); resolve(answer) })
    document.body.appendChild(dialog)
    dialog.showModal()
    dialog.querySelector("[data-answer=yes]").focus()
  })
}

window.addEventListener("click", e => {
  const el = e.target.closest && e.target.closest("[data-confirm]")
  if (!el) return
  e.preventDefault()
  e.stopImmediatePropagation()
  const message = el.getAttribute("data-confirm")
  askConfirm(message).then(ok => {
    if (!ok || !el.isConnected) return
    el.removeAttribute("data-confirm")
    try { el.click() } finally { el.setAttribute("data-confirm", message) }
  })
}, true)

// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import "phoenix_html"
// Establish Phoenix Socket and LiveView configuration.
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import {hooks as colocatedHooks} from "phoenix-colocated/gorgon"
import topbar from "../vendor/topbar"

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: {_csrf_token: csrfToken},
  hooks: {...colocatedHooks},
})

// Show progress bar on live navigation and form submits
topbar.config({barColors: {0: "#29d"}, shadowColor: "rgba(0, 0, 0, .3)"})
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())

// connect if there are any LiveViews on the page
liveSocket.connect()

// Inside the Tauri overlay shell (window.__TAURI__ is injected there):
// show shell-only controls, and send [data-shell] clicks ("collapse",
// "expand"; data-path expands to that page) to the shell. In a browser these elements act normally.
const tauri = window.__TAURI__
if (tauri) document.documentElement.classList.add("in-shell")
document.addEventListener("click", e => {
  const el = e.target.closest("[data-shell]")
  if (!el || !tauri) return
  e.preventDefault()
  const args = el.dataset.path ? {path: el.dataset.path} : {}
  tauri.core.invoke(el.dataset.shell, args).catch(err => console.error("shell:", err))
})

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket

// The lines below enable quality of life phoenix_live_reload
// development features:
//
//     1. stream server logs to the browser console
//     2. click on elements to jump to their definitions in your code editor
//
if (process.env.NODE_ENV === "development") {
  window.addEventListener("phx:live_reload:attached", ({detail: reloader}) => {
    // Enable server log streaming to client.
    // Disable with reloader.disableServerLogs()
    reloader.enableServerLogs()

    // Open configured PLUG_EDITOR at file:line of the clicked element's HEEx component
    //
    //   * click with "c" key pressed to open at caller location
    //   * click with "d" key pressed to open at function component definition location
    let keyDown
    window.addEventListener("keydown", e => keyDown = e.key)
    window.addEventListener("keyup", _e => keyDown = null)
    window.addEventListener("click", e => {
      if(keyDown === "c"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtCaller(e.target)
      } else if(keyDown === "d"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtDef(e.target)
      }
    }, true)

    window.liveReloader = reloader
  })
}

