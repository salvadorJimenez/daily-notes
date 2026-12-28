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
  // Creation dialog only (boards-redesign B10): closing on success lets the
  // native <dialog> return focus to where it came from before the frame is
  // emptied.
  static values = { closeOnSuccess: Boolean }

  connect() {
    this.element.showModal()
  }

  close() {
    this.element.close()
  }

  // Creation dialog only: a second submit while one is in flight would
  // create a duplicate. Runs before Turbo's document-level submit listener.
  guardSubmit(event) {
    if (this.submitting) event.preventDefault()
    else this.submitting = true
  }

  // Creation dialog only: a 404 or 500 page has no matching frame, so Turbo
  // would replace the dialog and lose the typed values. A 422 is the server's
  // own re-render of this dialog and goes through.
  checkResponse(event) {
    const { succeeded, statusCode } = event.detail.fetchResponse
    if (!succeeded && statusCode !== 422) event.preventDefault()
  }

  handleSubmitEnd(event) {
    this.submitting = false
    if (!event.detail.success) this.showError()
    else if (this.closeOnSuccessValue) this.close()
  }

  showError() {
    if (this.hasErrorTarget) this.errorTarget.hidden = false
  }
}
