import { Controller } from "@hotwired/stimulus"

// Debounced blur -> requestSubmit() (spec: note-editor "Autosave on blur,
// no explicit save button"). Blur is not a native submit trigger, so this
// controller bridges it: on `focus`, it remembers the field's current
// value; on `blur` (or `change`, for checkboxes), if the value actually
// changed since focus, it waits a short debounce window then submits the
// enclosing form. An unmodified blur is a no-op — it must not create a
// spurious save (spec: "Unmodified blur does not create a spurious save
// conflict"). A blur that leaves the field blank/whitespace-only is also a
// no-op (design.md decision #5: debounce + skip both no-op AND
// blank-content blur) — clearing a field back to empty must not persist
// blank content. Placed on the `<form>` itself
// (`data-controller="autosave"` in notes/_title.html.erb) so `this.element`
// is always the form to submit.
//
// Leaving the page must not drop an edit that was never submitted (inside the
// debounce window, or with the field still focused): disconnect sends it with
// a keepalive fetch, because a removed form can no longer be submitted.
const DEBOUNCE_MS = 300

export default class extends Controller {
  connect() {
    this.timeout = null
    this.field = null
    // Any submit (the debounced one or Enter) settles the current value, so a
    // leave right after it sends nothing twice. A failed one is undone, so the
    // next blur or leave sends the value again.
    this.onSubmit = () => {
      if (!this.field) return
      this.settledBefore = this.field.dataset.autosaveOriginalValue
      this.remember(this.field)
    }
    this.onSubmitEnd = (event) => {
      if (!event.detail.success && this.field && this.settledBefore !== undefined) {
        this.field.dataset.autosaveOriginalValue = this.settledBefore
      }
    }
    this.element.addEventListener("submit", this.onSubmit)
    this.element.addEventListener("turbo:submit-end", this.onSubmitEnd)
  }

  focus(event) {
    this.field = event.target
    this.remember(this.field)
  }

  save(event) {
    if (!this.unsaved(event.target)) return

    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => this.element.requestSubmit(), DEBOUNCE_MS)
  }

  remember(field) {
    field.dataset.autosaveOriginalValue = String(this.fieldValue(field))
  }

  unsaved(field) {
    const value = this.fieldValue(field)
    if (String(value) === field.dataset.autosaveOriginalValue) return false
    return !(typeof value === "string" && value.trim() === "")
  }

  fieldValue(field) {
    return field.type === "checkbox" ? field.checked : field.value
  }

  disconnect() {
    clearTimeout(this.timeout)
    this.element.removeEventListener("submit", this.onSubmit)
    this.element.removeEventListener("turbo:submit-end", this.onSubmitEnd)
    if (this.field && this.unsaved(this.field)) this.flush()
  }

  // The streams are still rendered, so the page now on screen (its sidebar
  // row) shows the saved value.
  async flush() {
    this.remember(this.field)
    const response = await fetch(this.element.action, {
      method: "POST",
      headers: {
        "Accept": "text/vnd.turbo-stream.html",
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content
      },
      body: new URLSearchParams(new FormData(this.element)),
      keepalive: true
    })
    if (response.ok && response.headers.get("Content-Type")?.includes("turbo-stream")) {
      window.Turbo.renderStreamMessage(await response.text())
    }
  }
}
