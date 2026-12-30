import { Controller } from "@hotwired/stimulus"
import { explainFailure, notifyUnsaved, renewStaleSession } from "failed_responses"

const SAVE_FAILED = "No se pudo guardar la etiqueta."

// "Etiquetas" editor of the task detail dialog (boards-redesign B5): creates,
// renames and recolors the board's labels with its own requests, so the task
// form around it, and its unsaved edits, stay as they are. The server answers
// with turbo streams (options, editor rows, cards), or with a 422 whose text
// says what was wrong. Any other failure is told as for the forms
// (failed_responses.js). Deleting uses the shared confirmation dialog.
//
// Requests go one at a time, in the order asked. Guardar first applies the rows
// still holding something unapplied, and sends the task only once they are all
// saved (odd/tasks/data-loss-audit.md F5).
export default class extends Controller {
  static targets = ["toggle", "editor", "error"]
  static values = { url: String }

  connect() {
    this.queue = Promise.resolve()
    this.pending = new Map()
    // On the task's form, so as to run before anything else hears the submit.
    this.form = this.element.closest("form")
    this.beforeSaving = (event) => this.applyFirst(event)
    this.form.addEventListener("submit", this.beforeSaving)
  }

  disconnect() {
    this.form.removeEventListener("submit", this.beforeSaving)
  }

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

  create(event) {
    this.apply(this.row(event))
  }

  update(event) {
    this.apply(this.row(event))
  }

  row(event) {
    return event.target.closest("[data-label-row]")
  }

  // Queues the row as it is now; true once it is saved. A double press asks for
  // the same thing, so it creates one label.
  apply(row) {
    const name = row.querySelector("[data-label-name]").value
    const color = row.querySelector("[data-label-color]").value
    const key = [row.dataset.url, name, color].join("\n")
    if (!this.pending.has(key)) {
      if (!this.pending.size) this.errorTarget.hidden = true
      const done = this.queue.then(() => this.send(row, name, color))
      this.queue = done
      this.pending.set(key, done.finally(() => this.pending.delete(key)))
    }
    return this.pending.get(key)
  }

  // A row with a `url` is a label's; the other one creates.
  async send(row, name, color) {
    const { url } = row.dataset
    const body = new FormData()
    body.append("label[name]", name)
    body.append("label[color]", color)

    try {
      await renewStaleSession()
      const response = await fetch(url || this.urlValue, {
        method: url ? "PATCH" : "POST",
        headers: {
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content,
          Accept: "text/vnd.turbo-stream.html"
        },
        body
      })
      // A 422 in plain text says what is wrong with the label.
      if (response.status === 422 && response.headers.get("Content-Type")?.startsWith("text/plain")) {
        this.fail(await response.text())
        return false
      }
      if (!response.ok || response.redirected) {
        explainFailure(this.errorTarget, response, SAVE_FAILED)
        return false
      }

      this.render(row, name, color, await response.text())
      return true
    } catch {
      explainFailure(this.errorTarget, null, SAVE_FAILED)
      return false
    }
  }

  // Shows what was saved, never over what was typed since it was sent.
  render(row, name, color, html) {
    const nameField = row.querySelector("[data-label-name]")
    const colorField = row.querySelector("[data-label-color]")
    const streams = document.createElement("template")
    streams.innerHTML = html

    if (!row.dataset.url) {
      if (nameField.value === name) {
        nameField.value = ""
        if (row.contains(document.activeElement) || document.activeElement === document.body) nameField.focus()
      }
    } else {
      if (nameField.value !== name || colorField.value !== color) {
        streams.content.querySelector(`turbo-stream[target="${row.id}"]`)?.remove()
      }
      nameField.defaultValue = name
      if (colorField.value === color) {
        for (const option of colorField.options) option.defaultSelected = option.value === color
      }
    }
    window.Turbo.renderStreamMessage(streams.innerHTML)
  }

  // Guardar, with something unapplied or on its way: the label fields are not
  // part of the task's form, so they are saved first.
  applyFirst(event) {
    if (!this.holding && !this.pending.size && !this.unapplied.length) return

    event.preventDefault()
    event.stopPropagation()
    if (!this.holding) this.applyThenSave(event.submitter)
  }

  async applyThenSave(submitter) {
    this.holding = true
    this.dispatch("holding")
    await this.queue
    let applied = true
    for (const row of this.unapplied) {
      const saved = await this.apply(row)
      applied &&= saved
    }
    // Once the answers are on screen.
    await new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)))
    this.holding = false

    // A closed dialog is still sent; a replaced one cannot be.
    if (applied && this.form.isConnected) return this.form.requestSubmit(submitter)
    notifyUnsaved(this.form)
    this.dispatch("released")
    if (this.editorTarget.hidden) this.toggle()
  }

  get unapplied() {
    return [...this.element.querySelectorAll("[data-label-row]")].filter((row) => {
      const name = row.querySelector("[data-label-name]")
      if (!row.dataset.url) return name.value.trim() !== ""

      const color = row.querySelector("[data-label-color]")
      return name.value !== name.defaultValue || !color.selectedOptions[0]?.defaultSelected
    })
  }

  fail(message) {
    this.errorTarget.textContent = message
    this.errorTarget.hidden = false
  }
}
