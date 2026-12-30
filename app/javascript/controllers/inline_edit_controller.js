import { Controller } from "@hotwired/stimulus"

// Toggles between a static "display" element and an inline text-input
// "form" (spec: notes-crud "Inline folder creation", "Inline note creation
// inside a folder" [rename only — creation has no display state],
// "Rename via Context Menu"). Reused for the NOTAS section's "+ Nueva
// carpeta" create-affordance and for Folder/Note row rename — no modal, no
// server round-trip needed to switch modes: the form is already rendered
// server-side (blank for creation, pre-filled for rename), just hidden
// until activated. The `display` target is optional: the create-affordance
// has no display counterpart to hide (the "+" trigger stays visible).
//
// T3/S3 — the sidebar's CREATE rows (folders/_new_form, boards/_new_form)
// opt in to auto-close: the discard/submit actions are declared on the form
// row element itself (`data-action` in those partials), so a focusout that
// leaves the form (click elsewhere, tab away) or an Escape press hides the
// row again and discards the draft — while an Enter submit is left alone
// (the in-flight guard) and the turbo_stream response replaces the row with
// a fresh hidden copy (Stimulus re-binds the actions on the new element, so
// there is no stale listener, no double handling). Rename rows
// (Folder/Note/Board/Column/Task) do NOT declare these actions: blurring a
// rename form keeps its current behavior (nothing happens until Enter).
export default class extends Controller {
  static targets = ["display", "form", "input"]

  activate() {
    this.submitting = false
    if (this.hasDisplayTarget) this.displayTarget.hidden = true
    this.formTarget.hidden = false
    if (this.hasInputTarget) {
      this.inputTarget.focus()
      this.inputTarget.select()
    }
  }

  // Focus left the form row: `relatedTarget` is where focus landed (null
  // when focus went to body/nowhere). Focus moving to another element
  // INSIDE the form keeps it open; a submit already in flight is left
  // alone (its response replaces the row), and so is a row showing why its
  // text could not be saved.
  discardOnFocusout(event) {
    if (this.submitting || this.failed) return
    if (this.formTarget.contains(event.relatedTarget)) return
    this.discard()
  }

  discardOnEscape(event) {
    if (event.key === "Escape") this.discard()
  }

  // Rename rows only close on Esc once their save has failed.
  discardFailed() {
    if (this.failed) this.discard()
  }

  get failed() {
    return Boolean(this.formTarget.querySelector("[data-failure-message]:not([hidden])"))
  }

  // Enter → Turbo submit in flight: don't discard mid-flight.
  noteSubmitStarted() {
    this.submitting = true
  }

  noteSubmitEnded() {
    this.submitting = false
  }

  // Opt-in (notes/_title) on `turbo:before-cache`: the snapshot Turbo restores
  // must show the edited value, back in display mode.
  settle() {
    if (this.formTarget.hidden) return
    const value = this.inputTarget.value
    if (value.trim() === "") return this.discard()

    this.inputTarget.defaultValue = value
    this.displayTarget.textContent = value
    this.displayTarget.hidden = false
    this.formTarget.hidden = true
  }

  discard() {
    // Hiding the focused input fires a second focusout — already closed.
    if (this.formTarget.hidden) return
    if (this.hasDisplayTarget) this.displayTarget.hidden = false
    this.formTarget.hidden = true
    const form = this.formTarget.querySelector("form")
    if (form) form.reset()
    // A response held while typing can be shown now (kept_edits.js).
    this.dispatch("closed")
  }
}
