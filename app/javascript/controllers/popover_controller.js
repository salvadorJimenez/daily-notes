import { Controller } from "@hotwired/stimulus"

// Generic dropdown/menu popover: toggles a hidden panel open/closed on the
// trigger's click, closes on outside click or Escape. Reused for the "+
// Agregar bloque" type picker (WU4, app/views/notes/_add_block.html.erb)
// and the row Context Menu (WU5) — no menu-specific logic lives here, only
// open/close state (design.md decision #7: reusable `popover`, no modal
// infra).
export default class extends Controller {
  static targets = ["panel"]

  connect() {
    this.boundClose = this.closeOnOutsideClick.bind(this)
    this.boundEscape = this.closeOnEscape.bind(this)
  }

  toggle() {
    if (this.panelTarget.hidden) {
      this.open()
    } else {
      this.close()
    }
  }

  open() {
    this.panelTarget.hidden = false
    document.addEventListener("click", this.boundClose)
    document.addEventListener("keydown", this.boundEscape)
  }

  close() {
    this.panelTarget.hidden = true
    document.removeEventListener("click", this.boundClose)
    document.removeEventListener("keydown", this.boundEscape)
  }

  closeOnOutsideClick(event) {
    if (!this.element.contains(event.target)) this.close()
  }

  closeOnEscape(event) {
    if (event.key === "Escape") this.close()
  }

  disconnect() {
    this.close()
  }
}
