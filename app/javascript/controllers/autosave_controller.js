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
// (`data-controller="autosave"` in each blocks/{type}/_form.html.erb
// partial) so `this.element` is always the form to submit.
const DEBOUNCE_MS = 300

export default class extends Controller {
  connect() {
    this.timeout = null
  }

  focus(event) {
    event.target.dataset.autosaveOriginalValue = String(this.fieldValue(event.target))
  }

  save(event) {
    const field = event.target
    const currentValue = this.fieldValue(field)
    if (String(currentValue) === field.dataset.autosaveOriginalValue) return
    if (typeof currentValue === "string" && currentValue.trim() === "") return

    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => this.element.requestSubmit(), DEBOUNCE_MS)
  }

  fieldValue(field) {
    return field.type === "checkbox" ? field.checked : field.value
  }

  disconnect() {
    clearTimeout(this.timeout)
  }
}
