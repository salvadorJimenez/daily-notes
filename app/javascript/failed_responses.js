// Saves that fail or are redirected (odd/tasks/data-loss-audit.md, C1, C2, D1,
// D2 and H4). A form opts in with `data-keep-on-failure` and holds a
// `[data-failure-message="No se pudo …"]` element. Turbo must not render the
// answer, which would replace the page, the frame or the dialog holding the
// typed text: the form stays as it is and says what happened.
//
// After a lost session or a refused CSRF token, the next send first takes a
// fresh token, so that retrying works once the user has signed in again.
import { freshPage } from "editor/session"

const FORM = "form[data-keep-on-failure]"
const MESSAGE = "[data-failure-message]"
// On the server's own re-render of a dialog it did not save (a failed write, or
// a card changed elsewhere): it carries the typed values and its message, so
// Turbo renders it.
const RERENDERED = "X-Form-Rerendered"

const CAUSES = {
  "failed": "Inténtalo de nuevo.",
  "offline": "Sin conexión. Inténtalo de nuevo cuando vuelva.",
  "gone": "Ya no existe: se borró en otro lugar. Copia el texto antes de recargar la página."
}
// Around the sign-in link, which opens a new tab: this one keeps the text.
const SIGNED_OUT = "Tu sesión terminó. El texto sigue aquí: "
const SIGN_IN_LINK = "inicia sesión de nuevo"
const SIGNED_OUT_END = " en otra pestaña y vuelve a intentarlo."

// Answers Turbo was stopped from rendering, until their submission ends.
const rejected = new WeakMap()
let staleToken = false

const meta = (name) => document.querySelector(`meta[name="${name}"]`)?.content

function write(message, base, cause, signedOut = SIGNED_OUT) {
  if (cause === "signed-out") {
    const link = document.createElement("a")
    link.href = meta("sign-in-path")
    link.target = "_blank"
    link.rel = "noopener"
    link.textContent = SIGN_IN_LINK
    message.replaceChildren(`${base} ${signedOut}`, link, SIGNED_OUT_END)
  } else {
    message.textContent = `${base} ${CAUSES[cause]}`
  }
  message.hidden = false
}

function hide(form) {
  const message = form.querySelector(MESSAGE)
  if (message) message.hidden = true
}

// Takes the token of a fresh page while the same user is still signed in.
async function renewSession() {
  try {
    const fresh = await freshPage("/", meta("sign-in-path"))
    if (typeof fresh === "string") return fresh
    if (fresh.page.querySelector('meta[name="current-user-id"]')?.content !== meta("current-user-id")) {
      return "signed-out"
    }

    fresh.adoptToken()
    staleToken = false
    return "renewed"
  } catch {
    return "offline"
  }
}

export async function renewStaleSession() {
  if (staleToken) await renewSession()
}

// Says in `message` why a save did not happen, after `base` ("No se pudo …").
// `response` is null when the request never got one. `signedOut` replaces the
// words before the sign-in link, where no typed text is waiting.
export function explainFailure(message, response, base = message.dataset.failureMessage, signedOut = SIGNED_OUT) {
  if (!response) return write(message, base, "offline")

  const toSignIn = response.redirected && new URL(response.url).pathname === meta("sign-in-path")
  if (response.status === 401 || toSignIn) {
    staleToken = true
    return write(message, base, "signed-out", signedOut)
  }
  if (response.status === 404 && !response.redirected) return write(message, base, "gone")

  write(message, base, "failed")
  // Most likely a refused CSRF token: from a session that ended, or from before
  // the last sign in.
  if (response.status !== 422) return
  staleToken = true
  renewSession().then((state) => {
    // Unless the form was discarded in the meantime.
    if (state === "signed-out" && !message.hidden) write(message, base, "signed-out", signedOut)
  })
}

// Capture phase on the document, so that this runs before the form's own
// controllers: they must see a redirected answer as a failure.
function onForm(type, handler) {
  document.addEventListener(type, (event) => {
    const form = event.target
    if (form instanceof HTMLFormElement && form.matches(FORM)) handler(event, form)
  }, true)
}

onForm("turbo:before-fetch-request", (event) => {
  if (!staleToken) return

  event.preventDefault()
  const { fetchOptions, resume } = event.detail
  renewSession().then(() => {
    fetchOptions.headers["X-CSRF-Token"] = meta("csrf-token")
    resume()
  })
})

onForm("turbo:submit-start", (_event, form) => hide(form))

onForm("turbo:before-fetch-response", (event, form) => {
  const { response } = event.detail.fetchResponse
  if (response.ok && !response.redirected) return
  if (response.headers.has(RERENDERED)) return

  event.preventDefault()
  rejected.set(form, response)
})

onForm("turbo:submit-end", (event, form) => {
  const response = rejected.get(form)
  rejected.delete(form)
  // Without a rejected answer only a network error is a failure: a submission
  // Turbo cancelled for the next one ends with neither.
  if (!response && !event.detail.error) return

  event.detail.success = false
  explainFailure(form.querySelector(MESSAGE), response)
})

// Discarding the typed text discards its message.
onForm("reset", (_event, form) => hide(form))

// Saves that failed with nothing on screen to say so in place. The notice takes
// no focus, and sits in the open dialog if any: everything outside it is inert.
// Outside <body> otherwise, so that it outlives a visit and is never cached.
const notices = document.createElement("div")
notices.className = "unsaved-notices"
notices.setAttribute("role", "alert")
// Styled here: the flash classes dismiss themselves and this one has to stay.
notices.style.cssText = "position:fixed;right:1rem;bottom:1rem;z-index:30;max-width:min(24rem,calc(100vw - 2rem))"

function place() {
  if (!notices.childElementCount) return notices.remove()
  const host = document.querySelector("dialog[open]") || document.documentElement
  if (notices.parentElement !== host) host.append(notices)
}
new MutationObserver(place).observe(document.documentElement, { subtree: true, childList: true, attributeFilter: ["open"] })

export function forgetUnsaved(key) {
  notices.querySelector(`[data-key="${key}"]`)?.remove()
  place()
}

// Shows `content` as a notice, in place of the one under the same `key`.
function notify(key, ...content) {
  const notice = document.createElement("p")
  notice.dataset.key = key
  notice.style.cssText = "margin:.5rem 0 0;padding:.75rem 1rem;border:1px solid var(--color-error-strong);" +
    "border-radius:.5rem;background:var(--color-surface);color:var(--color-text)"
  const dismiss = document.createElement("button")
  dismiss.type = "button"
  dismiss.textContent = "Entendido"
  dismiss.addEventListener("click", () => forgetUnsaved(key))
  notice.append(...content, " ", dismiss)
  forgetUnsaved(key)
  notices.append(notice)
  place()
}

// A notice that says why a save did not happen, as `explainFailure` does.
export function notifyFailure(key, response, base, signedOut) {
  const message = document.createElement("span")
  notify(key, message)
  explainFailure(message, response, base, signedOut)
}

// A note save refused after the note was left (editor_controller.js): the text
// waits there, in this tab, for the user to choose.
export function notifyNoteConflict(key, title) {
  notify(key, `No se guardó la nota «${title}»: cambió en otro lugar. Ábrela para elegir qué versión conservar.`)
}

// `form` is a task dialog's; `gone` when its task no longer exists.
export function notifyUnsaved(form, gone = false) {
  const dialog = form.closest("dialog")
  if (form.isConnected && dialog.open) return

  const { taskDraftKeyValue: key, taskDraftCreationValue: creation } = dialog.dataset
  const field = form.querySelector('[name="task[name]"]')
  // The name on its card; a new task has only the typed one.
  const name = (creation ? field.value : field.defaultValue) || "Sin título"
  const rest = gone ? ": ya no existe, se borró en otro lugar."
    : ". Los cambios que escribiste se conservan al volver a abrirla."
  notify(key, `No se guardó la tarea «${name}»${rest}`)
}
