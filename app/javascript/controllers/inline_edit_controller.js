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
export default class extends Controller {
  static targets = ["display", "form", "input"]

  activate() {
    if (this.hasDisplayTarget) this.displayTarget.hidden = true
    this.formTarget.hidden = false
    if (this.hasInputTarget) {
      this.inputTarget.focus()
      this.inputTarget.select()
    }
  }
}
