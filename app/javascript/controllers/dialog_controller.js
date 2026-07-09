import { Controller } from "@hotwired/stimulus"

// Wraps a native <dialog> element (design.md decision #7: no modal infra —
// native <dialog>.showModal() gives focus-trap/backdrop/Escape for free).
// Used by the Delete Confirmation Dialog (spec: notes-crud "Contents-aware
// delete confirmation copy", "Cancelling the dialog leaves data
// untouched") — the dialog is loaded into an always-present empty Turbo
// Frame (`#delete-dialog`, see app/views/layouts/application.html.erb), so
// `connect()` fires every time a fresh confirmation is navigated into the
// frame, self-opening the modal without any explicit "open" call from the
// trigger link.
export default class extends Controller {
  connect() {
    this.element.showModal()
  }

  close() {
    this.element.close()
  }
}
