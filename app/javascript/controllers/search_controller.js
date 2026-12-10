// Sidebar note search (notes-sidebar-improvements T7/S7, decision L3 "Caja
// en el sidebar, busca en título y contenido").
//
// Debounces the search input (~250 ms) and, for queries of 2+ characters,
// sets the "search-results" Turbo Frame's `src` to GET /search?q=... so
// Turbo fetches the results into the panel (server-side matching, see
// SearchesController/Note.matching). Queries shorter than 2 characters
// (and Escape) clear the input and the results instead — no fetch.
//
// Clicking a result is a normal full-page link visit: the new page
// re-renders the sidebar with the panel hidden and the input empty, so no
// extra close handling is needed for it.
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "frame", "panel"]
  static values = { url: String, minLength: { type: Number, default: 2 }, debounceMs: { type: Number, default: 250 } }

  connect() {
    this.debounceTimeout = null
  }

  disconnect() {
    clearTimeout(this.debounceTimeout)
  }

  input() {
    clearTimeout(this.debounceTimeout)
    const query = this.inputTarget.value.trim()

    if (query.length < this.minLengthValue) {
      this.clearResults()
      return
    }

    this.debounceTimeout = setTimeout(() => this.search(query), this.debounceMsValue)
  }

  // Escape clears the input and the results (spec decision L14) — drop the
  // pending debounce and the frame's contents, then hide the panel.
  clear() {
    clearTimeout(this.debounceTimeout)
    this.inputTarget.value = ""
    this.clearResults()
  }

  search(query) {
    this.panelTarget.hidden = false
    this.frameTarget.src = `${this.urlValue}?q=${encodeURIComponent(query)}`
  }

  clearResults() {
    this.frameTarget.removeAttribute("src")
    this.frameTarget.innerHTML = ""
    this.panelTarget.hidden = true
  }
}
