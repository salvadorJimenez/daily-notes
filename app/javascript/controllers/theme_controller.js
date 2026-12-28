import { Controller } from "@hotwired/stimulus"

const THEMES = ["light", "dark", "warm"]

// Applies the chosen theme to <html> and persists it in the `theme` cookie
// (1 year, SameSite=Lax) so the server renders the same theme on the very
// next request (see Themeable / Theming::Preference). Falls back to the OS
// `prefers-color-scheme` when no explicit choice has been made yet.
//
// Two controls use it: the floating light/dark toggle of the signed-out pages
// (`toggle`), and the settings menu's Claro / Oscuro / Cálido radios with the
// warm theme's intensity (boards-redesign B13, stored in `theme_intensity`).
//
// <html> outlives Turbo visits and is the source of truth: connect() re-syncs
// the controls from it, so a cached page never shows an older choice, and so
// the control matches the resolved theme when the server could not know it
// (Theming::Preference can't see prefers-color-scheme).
export default class extends Controller {
  static targets = ["sunIcon", "moonIcon", "choice", "intensity", "intensityGroup"]

  connect() {
    this.sync()
  }

  toggle() {
    this.apply(this.currentTheme() === "dark" ? "light" : "dark")
  }

  choose(event) {
    this.apply(event.target.value)
  }

  chooseIntensity(event) {
    this.store("data-theme-intensity", "theme_intensity", event.target.value)
  }

  apply(theme) {
    this.store("data-theme", "theme", theme)
    this.sync()
    // The settings menu changes height when the intensity shows or hides.
    this.dispatch("changed")
  }

  store(attribute, name, value) {
    document.documentElement.setAttribute(attribute, value)
    document.cookie = `${name}=${value}; path=/; max-age=31536000; SameSite=Lax`
  }

  sync() {
    const theme = this.currentTheme()
    const intensity = document.documentElement.getAttribute("data-theme-intensity")

    this.choiceTargets.forEach((radio) => { radio.checked = radio.value === theme })
    this.intensityTargets.forEach((radio) => { radio.checked = radio.value === intensity })
    this.intensityGroupTargets.forEach((group) => { group.hidden = theme !== "warm" })
    this.sunIconTargets.forEach((icon) => icon.classList.toggle("hidden", theme === "dark"))
    this.moonIconTargets.forEach((icon) => icon.classList.toggle("hidden", theme !== "dark"))
  }

  currentTheme() {
    const explicit = document.documentElement.getAttribute("data-theme")

    if (THEMES.includes(explicit)) return explicit

    return window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light"
  }
}
