import { Controller } from "@hotwired/stimulus"

// "Checklist" of the task dialogs (boards-redesign B6, S4): adds, removes and
// counts the rows of the task form (tasks/_checklist.html.erb). Nothing is sent
// from here: the dialog's Guardar saves the rows.
//
// The unsaved draft (task_draft_controller.js) keeps the whole list as the
// value of the hidden `state` field: [[id, text, done, removed]], id "" for an
// item that is not stored yet.
export default class extends Controller {
  static targets = ["list", "item", "field", "addButton", "template", "state", "count", "bar", "fill", "limit"]
  static values = { max: Number }

  connect() {
    this.sequence = Date.now()
    this.refresh()
    // What the server rendered is what an unchanged list looks like.
    this.stateTarget.defaultValue = this.stateTarget.value
  }

  // Enter in the new field, or its button: the text becomes a row and the field
  // is ready for the next one. It never submits the task.
  add(event) {
    if (event.isComposing) return
    event.preventDefault()

    const text = this.fieldTarget.value.trim()
    if (text && !this.full) {
      this.append(text)
      this.fieldTarget.value = ""
      this.refresh()
    }
    if (!this.fieldTarget.disabled) this.fieldTarget.focus()
  }

  // Enter in a row's text ends the rename.
  leave(event) {
    if (event.isComposing) return
    event.preventDefault()
    if (!this.fieldTarget.disabled) this.fieldTarget.focus()
  }

  ignore(event) {
    event.preventDefault()
  }

  remove(event) {
    const row = event.target.closest(".checklist__item")
    const shown = this.shownRows
    const index = shown.indexOf(row)
    const next = shown[index + 1] || shown[index - 1]

    if (this.idOf(row)) this.hide(row)
    else row.remove()
    this.refresh()

    const target = next ? next.querySelector(".checklist__remove") : this.fieldTarget
    target.focus()
  }

  refresh() {
    for (const row of this.itemTargets) this.name(row)

    const items = this.shownRows.filter((row) => this.textOf(row).value.trim())
    const done = items.filter((row) => this.checkOf(row).checked).length
    const percent = items.length ? Math.round((done * 100) / items.length) : 0

    this.countTarget.textContent = items.length ? `${done}/${items.length}` : ""
    this.countTarget.hidden = this.barTarget.hidden = !items.length
    this.fillTarget.style.width = `${percent}%`
    this.element.classList.toggle("checklist--complete", items.length > 0 && done === items.length)

    this.fieldTarget.disabled = this.addButtonTarget.disabled = this.full
    this.limitTarget.hidden = !this.full
    this.stateTarget.value = this.serialize()
  }

  // The draft put its list in `state`: show it. Stored items it does not know
  // were added since; those it knows that are gone are skipped. So is whatever
  // was written since the draft was made, judged by `original`, the list then.
  // With `changed` (the server will ask before overwriting) everything typed
  // in the draft comes back instead, and only what it left alone stays as now.
  restore({ detail }) {
    const draft = JSON.parse(this.stateTarget.value)
    const original = new Map(JSON.parse(detail.original || "[]").map(([id, ...item]) => [id, item]))
    for (const row of this.itemTargets.filter((row) => !this.idOf(row))) row.remove()
    const stored = new Map([...this.listTarget.children].map((row) => [this.idOf(row), row]))

    for (const [id, ...drafted] of draft) {
      const row = id ? stored.get(id) : this.append(drafted[0])
      if (!row) continue

      const now = [this.textOf(row).value, this.checkOf(row).checked, row.hidden]
      const before = id && original.get(id)
      const [text, done, removed] = drafted.map((value, i) => {
        const keep = before && (detail.changed ? value === before[i] : now[i] !== before[i])
        return keep ? now[i] : value
      })
      this.textOf(row).value = text
      this.checkOf(row).checked = done
      if (removed) this.hide(row)
    }
    this.refresh()
  }

  append(text) {
    const fragment = this.templateTarget.content.cloneNode(true)
    const row = fragment.querySelector(".checklist__item")
    const key = String(this.sequence++)
    for (const input of row.querySelectorAll("[name]")) input.name = input.name.replace("__KEY__", key)
    this.textOf(row).value = text
    this.listTarget.appendChild(row)
    return row
  }

  hide(row) {
    row.querySelector("[data-checklist-destroy]").value = "1"
    row.hidden = true
  }

  // The checkbox and the remove button are named after the item.
  name(row) {
    const text = this.textOf(row).value.trim()
    this.checkOf(row).setAttribute("aria-label", text)
    row.querySelector(".checklist__remove").setAttribute("aria-label", `Quitar «${text}»`)
  }

  serialize() {
    const rows = [...this.listTarget.children].map((row) =>
      [this.idOf(row), this.textOf(row).value, this.checkOf(row).checked, row.hidden])
    return JSON.stringify(rows)
  }

  // `itemTargets` lags behind a row just appended or removed: read the list.
  get shownRows() {
    return [...this.listTarget.children].filter((row) => !row.hidden)
  }

  get full() {
    return this.shownRows.length >= this.maxValue
  }

  idOf(row) {
    return row.dataset.itemId
  }

  textOf(row) {
    return row.querySelector(".checklist__text")
  }

  checkOf(row) {
    return row.querySelector(".checklist__check")
  }
}
