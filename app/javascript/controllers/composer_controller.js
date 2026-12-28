import { Controller } from "@hotwired/stimulus"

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
//   right away, and the sent text comes back if the request fails.
export default class extends Controller {
  static targets = ["trigger", "panel", "form", "field", "error"]
  static values = { optionsUrl: String, focusTrigger: Boolean }

  connect() {
    this.submitting = false
    this.watchPointer()
    if (!this.focusTriggerValue) return

    // The server replaced this element with a fresh copy (a column was just
    // created): bring the trigger back into view and take the focus the old
    // composer held, without stealing it from anywhere else.
    this.focusTriggerValue = false
    if (document.activeElement === document.body) {
      this.triggerTarget.focus()
      this.element.scrollIntoView({ block: "nearest", inline: "nearest" })
    }
  }

  disconnect() {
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
    this.fieldTarget.value = name
    this.errorTarget.hidden = true
  }

  // Turbo has already read the form data when the request starts.
  started() {
    this.sent = this.fieldTarget.value
    this.fieldTarget.value = ""
  }

  // Turbo would render an HTML error page (404, 500) over the board and lose
  // the typed text: handle every failed response here instead.
  checkResponse(event) {
    if (!event.detail.fetchResponse.succeeded) event.preventDefault()
  }

  ended(event) {
    this.submitting = false
    // Focus may have left while the request was in flight.
    if (event.detail.success) return this.dismissSoon()

    this.fieldTarget.value = [this.sent, this.fieldTarget.value].filter(Boolean).join(" ")
    this.errorTarget.hidden = false
  }

  // "Más opciones": the creation dialog opens in the always-present
  // `task-detail-dialog` frame (layout), prefilled with the typed name.
  // Closing first leaves focus on the trigger, which is where the native
  // <dialog> returns it.
  more() {
    const url = new URL(this.optionsUrlValue, window.location.origin)
    url.searchParams.set("name", this.singleLineName())
    this.close()
    document.getElementById("task-detail-dialog").src = url.toString()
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
