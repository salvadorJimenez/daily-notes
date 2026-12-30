import { Controller } from "@hotwired/stimulus"

// visual-improvements V1 (S1): when what is open (a note, or a board) is
// deleted the main panel is replaced by the empty state through a turbo_stream,
// which leaves the address bar and the tab title on what was deleted (a reload
// would 404). The replacement markup carries this controller so they go back to
// the root's WITHOUT adding a history entry (replaceState, not pushState).
export default class extends Controller {
  static values = { path: String, title: String }

  connect() {
    if (window.location.pathname === this.pathValue) return

    window.history.replaceState(window.history.state, "", this.pathValue)
    document.title = this.titleValue
  }
}
