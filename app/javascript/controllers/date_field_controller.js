import { Controller } from "@hotwired/stimulus"

// "Quitar fecha" next to the task dialogs' date field (boards-redesign B4):
// not every browser offers a way to empty a date input.
export default class extends Controller {
  static targets = ["input"]

  clear() {
    this.inputTarget.value = ""
    this.inputTarget.focus()
  }
}
