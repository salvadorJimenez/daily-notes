import { Controller } from "@hotwired/stimulus"

// visual-improvements V3 (S3, decision L8): the live-apply half of the note
// settings. Each radio group in shared/_settings_dialog carries
// `data-settings-attribute` (the <html> attribute to flip, e.g.
// "data-note-font") and `data-settings-preference` (the /preference column
// name, e.g. "note_font"); on a radio `change` this controller sets the
// attribute on document.documentElement IMMEDIATELY (so the open note
// editor restyles without any round trip) and then PATCHes the preference
// server-side so the server renders the same attributes on the next
// request (reload / Turbo navigation, see the layout's <html> tag).
//
// Storage is one discrete-step column on `users` per preference (like
// notes_sort); an invalid value is never persisted server-side (inclusion
// validation), and the JSON endpoint answers 204/422 — no redirect, no page
// change.
//
// <html> outlives Turbo visits, so connect() re-checks the groups' radios from
// it: a cached page (browser Back) never shows an older choice.
//
// boards-redesign B7 (S7): the board view switcher
// (boards/_view_switcher.html.erb) reuses this with
// `data-settings-scope`, a selector for the ancestor that takes the attribute
// instead of <html>.
export default class extends Controller {
  static values = { url: String }

  connect() {
    this.element.querySelectorAll("[data-settings-preference]").forEach((group) => {
      const value = document.documentElement.getAttribute(group.getAttribute("data-settings-attribute"))
      group.querySelectorAll("input[type=radio]").forEach((radio) => { radio.checked = radio.value === value })
    })
  }

  changePreference(event) {
    const input = event.target
    if (input.type !== "radio") return

    const group = input.closest("[data-settings-preference]")
    if (!group) return

    const attribute = group.getAttribute("data-settings-attribute")
    const preference = group.getAttribute("data-settings-preference")
    const scope = group.getAttribute("data-settings-scope")
    const target = scope ? this.element.closest(scope) : document.documentElement

    target.setAttribute(attribute, input.value)
    // An attribute inside <body> is part of Turbo's page snapshots: older ones
    // would bring the previous choice back on browser Back.
    if (scope) window.Turbo?.cache.clear()
    this.save(preference, input.value)
  }

  save(preference, value) {
    // The csrf-token meta tag only exists when forgery protection is on
    // (production/development); test renders pages without it, and a missing
    // token must never stop the request.
    const token = document.querySelector('meta[name="csrf-token"]')

    fetch(this.urlValue, {
      method: "PATCH",
      headers: {
        "Accept": "application/json",
        "Content-Type": "application/json",
        ...(token ? { "X-CSRF-Token": token.content } : {})
      },
      body: JSON.stringify({ preference: { [preference]: value } })
    })
  }
}
