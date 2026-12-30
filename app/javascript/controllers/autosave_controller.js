import { Controller } from "@hotwired/stimulus"
import { titleOf } from "editor/title_saves"

// The note title field (notes/_title.html.erb), on its `<form>`: saved on blur
// (after a short debounce), on Enter, and on leaving the note or the page. The
// saving itself (order, retries, the kept copy) is editor/title_saves.js; here
// the field and what the user sees of it.
const DEBOUNCE_MS = 300

const PROBLEMS = {
  "failed": "No se pudo guardar el título. Se reintentará al salir del campo o de la nota.",
  // Followed by the sign-in link and SIGNED_OUT_END.
  "signed-out": "Tu sesión terminó. El título se conserva en esta pestaña: ",
  "conflict": "La nota cambió en otro lugar y el título no se guardó. Cópialo y recarga la página."
}
const SIGN_IN_LINK = "inicia sesión de nuevo"
const SIGNED_OUT_END = " para guardarlo."

export default class extends Controller {
  static values = { title: String, version: Number, userId: Number, signInUrl: String }

  connect() {
    this.timeout = null
    this.entered = false
    this.field = this.element.querySelector('input[type="text"]')
    const wrap = this.element.closest(".note-editor__title-wrap")
    this.heading = wrap.querySelector("h1")
    this.status = wrap.querySelector(".note-editor__title-status")

    this.note = titleOf(this.userIdValue, this.element.getAttribute("action"))
    this.sent = this.note.open(this.signInUrlValue, { doc: this.titleValue, version: this.versionValue })
    // An unconfirmed title wins over the one the page was rendered with.
    if (this.sent !== this.titleValue) {
      this.field.value = this.field.defaultValue = this.heading.textContent = this.sent
    }
    this.listener = (saved) => this.answered(saved)
    this.note.listener = this.listener
    this.showProblem()

    this.onPageHide = () => {
      this.send()
      this.note.flush()
    }
    window.addEventListener("pagehide", this.onPageHide)
    this.note.retry()
  }

  disconnect() {
    clearTimeout(this.timeout)
    window.removeEventListener("pagehide", this.onPageHide)
    if (this.note.listener === this.listener) this.note.listener = null
    // Typed and not sent yet: it goes now. Otherwise retry what is unsaved, one
    // task later: by then a sidebar rename that replaced this field is known.
    if (this.field.value !== this.sent) this.send()
    else setTimeout(() => this.note.retry())
  }

  save() {
    this.entered = false
    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => this.send(), DEBOUNCE_MS)
  }

  submit(event) {
    event.preventDefault()
    this.entered = true
    this.send()
    // Already stored: there is no answer to wait for.
    if (this.note.stored(this.field.value)) this.close()
  }

  // A rename from the sidebar arrived while the title is open (kept_edits.js):
  // the field stays, and the next save expects the new title instead of being
  // refused as a conflict.
  held({ detail: { stream } }) {
    const form = stream.templateContent.querySelector("[data-autosave-title-value]")
    if (!form) return

    const server = { doc: form.dataset.autosaveTitleValue, version: Number(form.dataset.autosaveVersionValue) }
    // Nothing typed since the last send: the field shows the new title.
    const untouched = this.field.value === this.sent
    this.note.rebase(server, untouched)
    this.titleValue = server.doc
    this.versionValue = server.version
    if (untouched) this.field.value = server.doc
    this.sent = this.field.defaultValue = this.heading.textContent = server.doc
    this.showProblem()
  }

  send() {
    clearTimeout(this.timeout)
    const value = this.field.value
    if (value.trim() === "") return

    this.sent = this.field.defaultValue = value
    this.note.save(value)
  }

  // `saved` is the title the server now holds, or null after a failure.
  answered(saved) {
    this.showProblem()
    if (saved === null) return

    this.titleValue = saved
    this.versionValue = this.note.saved.version
    // Never close a field that holds something newer, or is being edited again.
    if (this.field.value !== saved) return
    if (this.entered || document.activeElement !== this.field) this.close()
  }

  close() {
    this.heading.textContent = this.field.value
    this.heading.hidden = false
    this.element.hidden = true
  }

  showProblem() {
    const { problem } = this.note
    this.status.textContent = PROBLEMS[problem] || ""
    this.status.hidden = !problem
    if (problem !== "signed-out") return

    const link = document.createElement("a")
    link.href = this.signInUrlValue
    link.textContent = SIGN_IN_LINK
    this.status.append(link, SIGNED_OUT_END)
  }
}
