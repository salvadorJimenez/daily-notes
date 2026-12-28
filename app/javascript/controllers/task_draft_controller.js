import { Controller } from "@hotwired/stimulus"

// Unsaved edits of task dialogs closed from the backdrop: dialog key → {field
// name: value}. Memory only, on purpose: it survives Turbo navigations and is
// gone on reload. Nothing here is ever sent to the server.
const drafts = new Map()

// The two task dialogs (tasks/show, tasks/new), alongside `dialog` — boards
// redesign B10, spec S14. A click on the backdrop closes them and keeps the
// unsaved edits, which come back with a notice when the same dialog is
// reopened. Cancelar, × and Esc discard them; a successful save clears them.
// Submitting refreshes the draft, so a failed save re-rendered by the server
// never gets an older one applied over it.
// The delete confirmation does not use this controller.
export default class extends Controller {
  static targets = ["field", "notice"]
  // `creation`: nothing in the form exists yet, so all of it is worth keeping.
  // `unsaved`: the server re-rendered the values of a failed save, so they
  // look like the defaults but are not stored.
  static values = { key: String, creation: Boolean, unsaved: Boolean }

  // After the controllers inside the dialog have connected: a restored field
  // may need one of them to show it (`task-draft:restored`).
  connect() {
    queueMicrotask(() => this.restoreDraft())
  }

  restoreDraft() {
    const draft = drafts.get(this.keyValue)
    if (!draft) return

    const restored = this.fieldTargets.filter((field) => this.restore(field, draft[this.draftKey(field)]))
    if (restored.length) this.noticeTarget.hidden = false
  }

  // A backdrop click targets the <dialog> itself (so does one on its padding,
  // hence the box check). The press must start there too: a text selection
  // dragged out of the dialog also ends in a click on it.
  pressed(event) {
    this.pressedOutside = this.outside(event)
  }

  clicked(event) {
    if (this.pressedOutside && this.outside(event)) {
      this.keep()
      this.element.close()
    }
    this.pressedOutside = false
  }

  discard() {
    drafts.delete(this.keyValue)
  }

  submitEnded(event) {
    if (event.detail.success) this.discard()
  }

  outside(event) {
    if (event.target !== this.element) return false

    const { left, right, top, bottom } = this.element.getBoundingClientRect()
    return event.clientX < left || event.clientX > right || event.clientY < top || event.clientY > bottom
  }

  keep() {
    const fields = this.fieldTargets.filter((field) => this.worthKeeping(field))
    if (!fields.length) return this.discard()

    drafts.set(this.keyValue, Object.fromEntries(fields.map((field) => [this.draftKey(field), this.current(field)])))
  }

  // Label checkboxes (boards-redesign B5) share a name: one entry per box,
  // holding whether it is checked.
  draftKey(field) {
    return field.type === "checkbox" ? `${field.name}=${field.value}` : field.name
  }

  current(field) {
    return field.type === "checkbox" ? field.checked : field.value
  }

  worthKeeping(field) {
    // A half-typed date reads as "": keeping it would look like a cleared one.
    if (field.validity.badInput) return false
    if (this.unsavedValue) return true
    if (field.type === "checkbox") return field.checked !== (!this.creationValue && field.defaultChecked)
    if (field.tagName === "SELECT") return !field.options[field.selectedIndex]?.defaultSelected
    if (this.creationValue) return field.value.trim() !== ""
    return field.value !== field.defaultValue
  }

  // True when the draft actually changed what the dialog shows.
  restore(field, value) {
    if (value === undefined || value === this.current(field)) return false
    // A column deleted since then is no longer a choice.
    if (field.tagName === "SELECT" && ![...field.options].some((option) => option.value === value)) return false
    // A name just typed in the composer is newer than the drafted one.
    if (this.creationValue && field.name === "task[name]" && field.value) return false

    if (field.type === "checkbox") field.checked = value
    else field.value = value
    this.dispatch("restored", { target: field })
    return true
  }
}
