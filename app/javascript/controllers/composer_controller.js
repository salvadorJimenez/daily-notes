import { Controller } from "@hotwired/stimulus"
import { explainFailure } from "failed_responses"

const OPEN_FAILED = "No se pudo abrir."

// What each composer of a page Turbo may cache holds, by the address it sends
// to. A rename drops those pages (sidebar_state_controller.js), so Back gets
// them from the server, without the typed text. Memory only, like the pages.
const cached = new Map()
let restoring = false
document.addEventListener("turbo:visit", ({ detail }) => { restoring = detail.action === "restore" })

// In-place composer for adding a card or a column (boards-redesign B10, spec
// S10, mockup design/boards-redesign/04-agregar-en-el-lugar.html): the
// trigger turns into a card-like form (boards/_composer.html.erb).
//
// - Only one composer is open at a time: opening dispatches
//   `composer:opened`, and every other instance closes itself.
// - S13: it closes when focus leaves it. That, and another composer opening,
//   keeps the typed text as a draft (it stays in the hidden field, so memory
//   only); Esc and the close button discard it. A request in flight or a
//   shown error keeps it open.
// - Enter submits, Shift+Enter does not; the saved name is a single line.
// - While a request is in flight nothing else is submitted. The field is
//   cleared as soon as the request starts, so typing the next name can begin
//   right away, and the sent text comes back if the request fails or is
//   redirected (failed_responses.js says why).
// - `closesOnSuccess` (the column composer): it closes once the column is
//   created and focuses its trigger, unless the next name is already typed
//   (odd/tasks/data-loss-audit.md E2). `list` is where the server appends.
// - Browser Back and Forward give the typed text back, also after a rename (H1).
export default class extends Controller {
  static targets = ["trigger", "panel", "form", "field", "error"]
  static values = { optionsUrl: String, closesOnSuccess: Boolean, list: String }

  connect() {
    this.submitting = false
    this.watchPointer()
    const key = this.formTarget.action
    this.remember = () => cached.set(key, this.fieldTarget.value)
    document.addEventListener("turbo:before-cache", this.remember)
    // Given back once: a later reconnect (the column is moved) must not bring
    // back a text sent or discarded since.
    if (restoring) this.fieldTarget.value ||= cached.get(key) || ""
    cached.delete(key)
  }

  disconnect() {
    document.removeEventListener("turbo:before-cache", this.remember)
    this.stopWaiting?.()
    clearTimeout(this.dismissTimer)
    for (const [type, listener] of this.pointerListeners) window.removeEventListener(type, listener, true)
  }

  // Closing moves the rest of the board, so it must wait until the gesture
  // that took the focus is over, or its click would land somewhere else. A
  // native drag cancels the pointer at its start: wait for `dragend` then.
  watchPointer() {
    this.pointerHeld = false
    this.dragging = false
    const release = () => {
      this.pointerHeld = false
      this.dismissSoon()
    }
    this.pointerListeners = Object.entries({
      pointerdown: () => { this.pointerHeld = true; this.dragging = false },
      dragstart: () => { this.dragging = true },
      pointercancel: () => { if (!this.dragging) release() },
      pointerup: release,
      dragend: release,
      contextmenu: release
    })
    for (const [type, listener] of this.pointerListeners) window.addEventListener(type, listener, true)
  }

  // Safari does not focus a clicked button: pressing anything but the field
  // must leave the focus where it is, or the press would close the composer.
  keepFocus(event) {
    if (event.target === this.fieldTarget) return

    event.preventDefault()
    if (!this.panelTarget.contains(document.activeElement)) this.fieldTarget.focus()
  }

  focusLeft() {
    if (!this.pointerHeld) this.dismissSoon()
  }

  // After the current event, so `document.activeElement` is settled and a
  // click has been delivered.
  dismissSoon() {
    clearTimeout(this.dismissTimer)
    this.dismissTimer = setTimeout(() => this.dismissIfLeft())
  }

  dismissIfLeft() {
    if (this.pointerHeld || this.submitting || !this.errorTarget.hidden) return
    // Still inside: Tab between field and buttons, or only the window lost
    // focus (the field stays the active element).
    if (this.panelTarget.contains(document.activeElement)) return

    this.dismiss()
  }

  open() {
    this.dispatch("opened")
    this.triggerTarget.hidden = true
    this.panelTarget.hidden = false
    this.fieldTarget.focus()
    this.panelTarget.scrollIntoView({ block: "nearest", inline: "nearest" })
  }

  closeOther(event) {
    if (event.target !== this.element) this.dismiss()
  }

  // Esc and the close button: discard the draft.
  close() {
    this.reset()
    this.triggerTarget.focus()
  }

  cancel(event) {
    if (event.isComposing) return
    event.preventDefault()
    this.close()
  }

  enter(event) {
    // Enter that confirms an IME composition is not a submit.
    if (event.isComposing) return
    event.preventDefault()
    this.formTarget.requestSubmit()
  }

  // Runs before Turbo's document-level submit listener, so preventing the
  // event here keeps Turbo from sending anything.
  submit(event) {
    const name = this.singleLineName()
    this.fieldTarget.focus()
    if (this.submitting || !name) {
      event.preventDefault()
      return
    }

    this.submitting = true
    this.fieldTarget.value = this.sent = name
    this.errorTarget.hidden = true
  }

  // Turbo has already read the form data when the request starts. What was
  // typed since then (failed_responses.js can delay the start) stays.
  started() {
    const { value } = this.fieldTarget
    if (value.startsWith(this.sent)) this.fieldTarget.value = value.slice(this.sent.length).trimStart()
  }

  ended(event) {
    this.submitting = false
    if (event.detail.success) {
      if (this.closesOnSuccessValue && !this.fieldTarget.value.trim()) return this.added()
      // Focus may have left while the request was in flight.
      return this.dismissSoon()
    }

    this.fieldTarget.value = [this.sent, this.fieldTarget.value].filter(Boolean).join(" ")
    this.errorTarget.hidden = false
  }

  // Closes, and takes back the focus the composer held, without stealing it
  // from anywhere else.
  added() {
    const active = document.activeElement
    const held = active === document.body || this.panelTarget.contains(active)
    this.reset()
    if (held) this.triggerTarget.focus()
  }

  // The column is appended before this slot, which moves it: keep it in view.
  appending(event) {
    if (event.detail.newStream.getAttribute("target") !== this.listValue) return

    const { render } = event.detail
    event.detail.render = async (stream) => {
      await render(stream)
      if (this.element.contains(document.activeElement)) {
        this.element.scrollIntoView({ block: "nearest", inline: "nearest" })
      }
    }
  }

  // "Más opciones": the creation dialog opens in the always-present
  // `task-detail-dialog` frame (layout), prefilled with the typed name. The
  // composer keeps the name until the dialog is here, and says why when it
  // cannot be (F2); leaving or cancelling it meanwhile calls the dialog off.
  // Closing first leaves focus on the trigger, which is where the native
  // <dialog> returns it.
  more() {
    this.stopWaiting?.()
    this.errorTarget.hidden = true
    const url = new URL(this.optionsUrlValue, window.location.origin)
    url.searchParams.set("name", this.singleLineName())
    const frame = document.getElementById("task-detail-dialog")
    const listeners = {
      "turbo:before-fetch-response": (event) => this.dialogAnswered(event, url.href),
      "turbo:fetch-request-error": () => {
        this.stopWaiting()
        if (!this.panelTarget.hidden) explainFailure(this.errorTarget, null, OPEN_FAILED)
      },
      "turbo:before-frame-render": (event) => this.showDialog(event)
    }
    for (const [type, listener] of Object.entries(listeners)) frame.addEventListener(type, listener)
    this.stopWaiting = () => {
      for (const [type, listener] of Object.entries(listeners)) frame.removeEventListener(type, listener)
    }
    frame.src = url.href
  }

  dialogAnswered(event, url) {
    // Another dialog was asked for instead.
    if (event.target.src !== url) return this.stopWaiting()

    const { response } = event.detail.fetchResponse
    const wanted = !this.panelTarget.hidden
    if (wanted && response.ok && !response.redirected) return

    event.preventDefault()
    this.stopWaiting()
    if (wanted) explainFailure(this.errorTarget, response, OPEN_FAILED)
  }

  showDialog(event) {
    this.stopWaiting()
    if (this.panelTarget.hidden) {
      event.detail.render = () => {}
      return
    }
    // What was typed while it was loading.
    event.detail.newFrame.querySelector('input[name="task[name]"]')?.setAttribute("value", this.singleLineName())
    this.close()
  }

  dismiss() {
    if (this.panelTarget.hidden) return

    this.panelTarget.hidden = true
    this.triggerTarget.hidden = false
  }

  reset() {
    this.dismiss()
    this.formTarget.reset()
    this.errorTarget.hidden = true
  }

  singleLineName() {
    return this.fieldTarget.value.replace(/\s*[\r\n]+\s*/g, " ").trim()
  }
}
