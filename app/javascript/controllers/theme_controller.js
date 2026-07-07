import { Controller } from "@hotwired/stimulus"

// Flips the explicit theme override and persists it in the `theme` cookie
// (1 year, SameSite=Lax) so the server renders the same theme on the very
// next request (see Themeable / Theming::Preference). Falls back to the
// OS `prefers-color-scheme` when no explicit choice has been made yet.
export default class extends Controller {
  toggle() {
    const next = this.isDark() ? "light" : "dark"

    document.documentElement.setAttribute("data-theme", next)
    document.cookie = `theme=${next}; path=/; max-age=31536000; SameSite=Lax`
  }

  isDark() {
    const explicit = document.documentElement.getAttribute("data-theme")

    if (explicit === "dark") return true
    if (explicit === "light") return false

    return window.matchMedia("(prefers-color-scheme: dark)").matches
  }
}
