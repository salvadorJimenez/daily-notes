import { Controller } from "@hotwired/stimulus"

// Toggles a password field between masked (type="password") and revealed
// (type="text"), swapping the trailing eye/eye-off icon to match — purely
// client-side, no page reload (design-brief §9 "Password fields add a
// trailing eye/eye-off icon button (toggles visibility, purely
// client-side)"). Vanilla classList/type swap only: no new dependency,
// CSP-safe (importmap-loaded, no inline script).
export default class extends Controller {
  static targets = ["input", "showIcon", "hideIcon", "button"]

  toggle() {
    const willReveal = this.inputTarget.type === "password"

    this.inputTarget.type = willReveal ? "text" : "password"
    this.showIconTarget.classList.toggle("hidden", willReveal)
    this.hideIconTarget.classList.toggle("hidden", !willReveal)
    this.buttonTarget.setAttribute("aria-label", willReveal ? "Ocultar contraseña" : "Mostrar contraseña")
  }
}
