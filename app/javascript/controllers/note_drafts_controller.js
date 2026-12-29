import { Controller } from "@hotwired/stimulus"
import { forgetOtherUsers, signOut } from "editor/note_drafts"

// Sits on the sign-out form, which every signed-in page renders: the kept note
// text (editor/note_drafts.js) never survives signing out nor reaches another
// user. An expired session keeps it, so signing in again recovers it.
export default class extends Controller {
  static values = { userId: Number }

  connect() {
    forgetOtherUsers(this.userIdValue)
  }

  forget() {
    signOut()
  }
}
