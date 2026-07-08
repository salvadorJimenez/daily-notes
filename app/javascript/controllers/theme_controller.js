import { Controller } from "@hotwired/stimulus"

// Flips the explicit theme override and persists it in the `theme` cookie
// (1 year, SameSite=Lax) so the server renders the same theme on the very
// next request (see Themeable / Theming::Preference). Falls back to the
// OS `prefers-color-scheme` when no explicit choice has been made yet.
//
// Additive: also keeps the sun/moon icon targets in sync via a `hidden`
// class swap (design decision "Icon swaps via hidden toggle, not
// innerHTML") — same pattern as password_visibility_controller. connect()
// re-syncs on load in case the server's guess (Theming::Preference, which
// can't see prefers-color-scheme) doesn't match the resolved theme.
export default class extends Controller {
  static targets = ["sunIcon", "moonIcon"]

  connect() {
    this.syncIcon()
  }

  toggle() {
    const next = this.isDark() ? "light" : "dark"

    document.documentElement.setAttribute("data-theme", next)
    document.cookie = `theme=${next}; path=/; max-age=31536000; SameSite=Lax`
    this.syncIcon()
  }

  syncIcon() {
    const dark = this.isDark()

    this.sunIconTarget.classList.toggle("hidden", dark)
    this.moonIconTarget.classList.toggle("hidden", !dark)
  }

  isDark() {
    const explicit = document.documentElement.getAttribute("data-theme")

    if (explicit === "dark") return true
    if (explicit === "light") return false

    return window.matchMedia("(prefers-color-scheme: dark)").matches
  }
}
