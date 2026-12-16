import { Controller } from "@hotwired/stimulus"

// visual-improvements V3 (S3, decision L8): the sidebar settings popover's
// live-apply half. Each radio group in _sidebar.html.erb carries
// `data-settings-attribute` (the <html> attribute to flip, e.g.
// "data-note-font") and `data-settings-preference` (the /preference column
// name, e.g. "note_font"); on a radio `change` this controller sets the
// attribute on document.documentElement IMMEDIATELY (so the open note
// editor restyles without any round trip) and then PATCHes the preference
// server-side so the server renders the same attributes on the next
// request (reload / Turbo navigation, see the layout's <html> tag).
//
// Storage is the 4 discrete-step columns on `users` (like notes_sort); an
// invalid value is never persisted server-side (inclusion validation), and
// the JSON endpoint answers 204/422 — no redirect, no page change.
export default class extends Controller {
  static values = { url: String }

  changePreference(event) {
    const input = event.target
    if (input.type !== "radio") return

    const group = input.closest("[data-settings-preference]")
    if (!group) return

    const attribute = group.getAttribute("data-settings-attribute")
    const preference = group.getAttribute("data-settings-preference")

    document.documentElement.setAttribute(attribute, input.value)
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
