import { Controller } from "@hotwired/stimulus"
import { explainFailure, renewStaleSession } from "failed_responses"

const SAVE_FAILED = "No se pudo guardar la etiqueta."

// "Etiquetas" editor of the task detail dialog (boards-redesign B5): creates,
// renames and recolors the board's labels with its own requests, so the task
// form around it, and its unsaved edits, stay as they are. The server answers
// with turbo streams (options, editor rows, cards), or with a 422 whose text
// says what was wrong. Any other failure is told as for the forms
// (failed_responses.js). Deleting uses the shared confirmation dialog.
export default class extends Controller {
  static targets = ["toggle", "editor", "error"]
  static values = { url: String }

  toggle() {
    this.editorTarget.hidden = !this.editorTarget.hidden
    this.toggleTarget.setAttribute("aria-expanded", !this.editorTarget.hidden)
  }

  // Enter in a name field applies that row; it never submits the task.
  enter(event) {
    if (event.isComposing) return
    event.preventDefault()
    this.row(event).querySelector("[data-label-apply]").click()
  }

  async create(event) {
    const row = this.row(event)
    if (!await this.save(row, this.urlValue, "POST")) return

    const name = row.querySelector("[data-label-name]")
    name.value = ""
    name.focus()
  }

  update(event) {
    const row = this.row(event)
    this.save(row, row.dataset.url, "PATCH")
  }

  row(event) {
    return event.target.closest("[data-label-row]")
  }

  // One request at a time, so a double press creates one label.
  async save(row, url, method) {
    if (this.saving) return false
    this.saving = true
    this.errorTarget.hidden = true

    const body = new FormData()
    body.append("label[name]", row.querySelector("[data-label-name]").value)
    body.append("label[color]", row.querySelector("[data-label-color]").value)

    try {
      await renewStaleSession()
      const response = await fetch(url, {
        method,
        headers: {
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content,
          Accept: "text/vnd.turbo-stream.html"
        },
        body
      })
      // A 422 in plain text says what is wrong with the label.
      if (response.status === 422 && response.headers.get("Content-Type")?.startsWith("text/plain")) {
        return this.fail(await response.text())
      }
      if (!response.ok || response.redirected) return explainFailure(this.errorTarget, response, SAVE_FAILED)

      window.Turbo.renderStreamMessage(await response.text())
      return true
    } catch {
      return explainFailure(this.errorTarget, null, SAVE_FAILED)
    } finally {
      this.saving = false
    }
  }

  fail(message) {
    this.errorTarget.textContent = message
    this.errorTarget.hidden = false
  }
}
