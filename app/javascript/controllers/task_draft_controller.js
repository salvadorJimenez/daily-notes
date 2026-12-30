import { Controller } from "@hotwired/stimulus"
import { forgetUnsaved, notifyUnsaved } from "failed_responses"

// Unsaved edits of task dialogs closed from the backdrop: dialog key →
// {version: the card's edit version they were made on, fields: {field name:
// {value, original}}}. Memory only, on purpose: it survives Turbo navigations
// and is gone on reload. Nothing here is sent before the user presses Guardar.
const drafts = new Map()

// The form of a save under way → its dialog's key and the draft as sent.
const sent = new WeakMap()

// A successful save clears the draft it sent, and no newer one. Heard here and
// not on the dialog, which may be gone when the answer arrives.
document.addEventListener("turbo:submit-end", ({ detail }) => {
  const form = detail.formSubmission.formElement
  const save = sent.get(form)
  if (!save) return

  sent.delete(form)
  const response = detail.fetchResponse?.response
  if (!detail.success || response?.redirected) return notifyUnsaved(form, response?.status === 404 && !response.redirected)
  if (JSON.stringify(drafts.get(save.key)) === save.draft) drafts.delete(save.key)
})

// A change this browser made outside the dialog (a card rename) is no conflict
// with a draft made just before it: the draft moves to the new version. One made
// on an older version stays there (odd/tasks/data-loss-audit.md T6).
document.addEventListener("turbo:before-fetch-response", ({ detail }) => {
  const step = detail.fetchResponse.response.headers.get("X-Task-Edit")
  if (!step) return

  const [id, from, to] = step.split(" ")
  const draft = drafts.get(`task-${id}`)
  if (draft?.version === from) draft.version = to
})

// The two task dialogs (tasks/show, tasks/new), alongside `dialog` — boards
// redesign B10, spec S14. A click on the backdrop closes them and keeps the
// unsaved edits, which come back with a notice when the same dialog is
// reopened; so does leaving the page (odd/tasks/data-loss-audit.md F1), and a
// reload asks first. Cancelar, × and Esc discard them, unless a save is under
// way: then they stay until it succeeds. A restored field is skipped when it
// was written since the draft was made (F3). The fields are disabled while
// saving (E5).
// If the card changed elsewhere since, everything typed comes back and is sent
// with the draft's version, so that the server says so before overwriting.
// The delete confirmation does not use this controller.
export default class extends Controller {
  static targets = ["field", "notice", "version"]
  // `creation`: nothing in the form exists yet, so all of it is worth keeping.
  // `unsaved`: the server re-rendered the values of a failed or refused save,
  // so they look like the defaults but are not stored. `conflict`: refused
  // because the card changed elsewhere.
  static values = { key: String, creation: Boolean, unsaved: Boolean, conflict: Boolean }

  // After the controllers inside the dialog have connected: a restored field
  // may need one of them to show it (`task-draft:restored`).
  connect() {
    forgetUnsaved(this.keyValue)
    queueMicrotask(() => this.restoreDraft())
  }

  restoreDraft() {
    const draft = drafts.get(this.keyValue)
    // A refused save already shows the typed values, over the current version.
    if (!draft || this.conflictValue) return

    const changed = this.hasVersionTarget && draft.version !== this.versionTarget.value
    const restored = this.fieldTargets.filter((field) =>
      this.restore(field, draft.fields[this.draftKey(field)], changed))
    if (!restored.length) return

    if (changed) this.versionTarget.value = draft.version
    this.noticeTarget.hidden = false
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
    if (!this.saving) drafts.delete(this.keyValue)
  }

  submitted(event) {
    this.keep()
    this.saving = true
    sent.set(event.target, { key: this.keyValue, draft: JSON.stringify(drafts.get(this.keyValue)) })
    // Once Turbo has read the form: disabled fields are not sent.
    this.locking = setTimeout(() => this.lock(event.target))
  }

  saveEnded() {
    clearTimeout(this.locking)
    this.saving = false
    this.unlock()
  }

  // The label editor applies its rows before the task is sent (labels_controller.js).
  hold() {
    this.keep()
    this.saving = true
  }

  release() {
    this.saving = false
  }

  // Before Turbo caches the page: a restored dialog would not be modal.
  leave() {
    if (this.element.open) this.keep()
    this.element.close()
    this.element.remove()
  }

  warn(event) {
    if (!this.element.open || !this.fieldTargets.some((field) => this.worthKeeping(field))) return

    event.preventDefault()
    event.returnValue = ""
  }

  // Everything but closing the dialog, so that nothing typed now is lost when
  // the answer empties it.
  lock(form) {
    const focused = document.activeElement
    this.locked = [...form.querySelectorAll("input, textarea, select, button")]
      .filter((control) => !control.disabled && !control.classList.contains("task-detail-dialog__cancel"))
    for (const control of this.locked) control.disabled = true
    this.focused = this.locked.includes(focused) ? focused : null
  }

  unlock() {
    for (const control of this.locked || []) control.disabled = false
    if (this.focused && [document.body, this.element].includes(document.activeElement)) this.focused.focus()
    this.locked = this.focused = null
  }

  outside(event) {
    if (event.target !== this.element) return false

    const { left, right, top, bottom } = this.element.getBoundingClientRect()
    return event.clientX < left || event.clientX > right || event.clientY < top || event.clientY > bottom
  }

  keep() {
    const fields = this.fieldTargets.filter((field) => this.worthKeeping(field))
    if (!fields.length) return this.discard()

    // A failed save shows what was typed as if it were stored: what is stored
    // stays the one noted when it was sent. So does the version of a refused
    // one, to be refused again if it is closed and reopened.
    const previous = this.unsavedValue ? drafts.get(this.keyValue) : null
    const version = (this.conflictValue && previous?.version) || (this.hasVersionTarget && this.versionTarget.value)
    drafts.set(this.keyValue, { version, fields: Object.fromEntries(fields.map((field) => {
      const name = this.draftKey(field)
      const original = previous?.fields[name] ? previous.fields[name].original : this.original(field)
      return [name, { value: this.current(field), original }]
    })) })
  }

  // What the server rendered, the field's value before anything was typed.
  original(field) {
    if (field.type === "checkbox") return field.defaultChecked
    if (field.tagName !== "SELECT") return field.defaultValue

    return ([...field.options].find((option) => option.defaultSelected) || field.options[0])?.value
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
    // Refused: what was sent as typed, and what was typed since.
    if (this.conflictValue) {
      return Boolean(drafts.get(this.keyValue)?.fields[this.draftKey(field)]) || this.edited(field)
    }
    return this.unsavedValue || this.edited(field)
  }

  edited(field) {
    if (field.type === "checkbox") return field.checked !== (!this.creationValue && field.defaultChecked)
    if (field.tagName === "SELECT") return !field.options[field.selectedIndex]?.defaultSelected
    // The checklist's rows as one value: "[]" is not an edit.
    if (this.creationValue && field.name !== "checklist") return field.value.trim() !== ""
    return field.value !== field.defaultValue
  }

  // True when the draft actually changed what the dialog shows. `changed`: the
  // card changed elsewhere since the draft was made.
  restore(field, entry, changed) {
    if (!entry || entry.value === this.current(field)) return false
    const { value, original } = entry
    // The checklist merges item by item (checklist_controller.js).
    const merged = field.name === "checklist"
    // Written since the draft was made: the newer value stays. Not after a
    // change the server will ask about; a move is never one of those.
    const asked = changed && field.tagName !== "SELECT"
    if (!this.creationValue && !merged && !asked && original !== this.original(field)) return false
    // A column deleted since then is no longer a choice.
    if (field.tagName === "SELECT" && ![...field.options].some((option) => option.value === value)) return false
    // A name just typed in the composer is newer than the drafted one.
    if (this.creationValue && field.name === "task[name]" && field.value) return false

    const before = this.current(field)
    if (field.type === "checkbox") field.checked = value
    else field.value = value
    this.dispatch("restored", { target: field, detail: { original: this.creationValue ? null : original, changed } })
    return this.current(field) !== before
  }
}
