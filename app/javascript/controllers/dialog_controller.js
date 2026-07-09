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
//
// A failed DELETE (5xx, dropped connection) otherwise leaves the confirm
// button silently re-enabled with no feedback — the user can't tell
// whether the delete went through. `turbo:submit-end` (fired on the
// confirm form, which bubbles up to this controller's `<dialog>` element)
// reports `event.detail.success`, covering both a non-2xx HTTP response
// and a network-level failure, so a single handler surfaces both.
export default class extends Controller {
  static targets = ["error"]

  connect() {
    this.element.showModal()
  }

  close() {
    this.element.close()
  }

  handleSubmitEnd(event) {
    if (!event.detail.success) this.showError()
  }

  showError() {
    if (this.hasErrorTarget) this.errorTarget.hidden = false
  }
}
