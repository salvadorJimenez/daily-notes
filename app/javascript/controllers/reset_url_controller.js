import { Controller } from "@hotwired/stimulus"

// visual-improvements V1 (S1): when the open note is deleted the main panel
// is replaced by the empty state through a turbo_stream, which leaves the
// address bar on the deleted note (a reload would 404). The replacement
// markup carries this controller so the address goes back to the root
// WITHOUT adding a history entry (replaceState, not pushState).
export default class extends Controller {
  static values = { path: String }

  connect() {
    if (window.location.pathname !== this.pathValue) {
      window.history.replaceState(window.history.state, "", this.pathValue)
    }
  }
}
