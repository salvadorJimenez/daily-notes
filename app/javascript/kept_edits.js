// A late response never replaces or closes what is being typed
// (odd/tasks/data-loss-audit.md, E1, E3 and E4).
//
// - A Turbo Stream that would replace a rename or title field being typed in is
//   held. It is rendered when the field is closed without saving, and dropped
//   when the field's own save is answered. The title field is told of it
//   instead (autosave_controller.js). A deletion of what is open goes through.
// - An answer for a task dialog that is no longer the one on screen is not
//   rendered over the one that is.
const DIALOG_FRAME = "task-detail-dialog"
const TITLE = "note-editor__title-input"
const FIELD = `.inline-form__input, .${TITLE}`

const sent = new WeakMap() // rename form → the text it last sent
const answered = new WeakMap() // rename form → the text the server confirmed
let held = [] // { row, html }

// The row, card or column header that `inline-edit` switches to a field.
const rowOf = (element) => element.closest('[data-controller~="inline-edit"]')

// Open, and focused or holding text that is not saved.
function typedIn(input) {
  if (input.closest("[hidden]") || answered.get(input.form) === input.value) return false

  return input === document.activeElement || input.value !== input.defaultValue
}

const typedInside = (element) => [...element.querySelectorAll(FIELD)].filter(typedIn)

// The fields being typed in that rendering `stream` would replace or remove.
function fieldsUnder(stream) {
  const { action } = stream
  if (!["append", "prepend", "replace", "update", "remove"].includes(action)) return []

  // Appending an element that is already on the page moves it.
  if (action === "append" || action === "prepend") {
    return [...stream.templateContent.children].flatMap((child) => {
      const existing = child.id && document.getElementById(child.id)
      return existing ? typedInside(existing).filter((input) => rowOf(input) === existing) : []
    })
  }

  return stream.targetElements.flatMap((target) => {
    // Removing what holds the field is a deletion; only its own row is kept.
    if (action === "remove") return typedInside(target).filter((input) => rowOf(input) === target)
    // A row's display part: its own field only, not those of what it holds.
    if (target.matches('[data-inline-edit-target="display"]')) {
      return typedInside(rowOf(target)).filter((input) => rowOf(input) === rowOf(target))
    }
    return typedInside(target)
  })
}

document.addEventListener("turbo:before-stream-render", (event) => {
  const stream = event.detail.newStream
  // The title is only kept from a rename: the empty state of a deleted note has
  // no title to give it.
  // The empty state stands for a deletion: nothing under it can be saved.
  if (stream.templateContent.querySelector(".main-panel__empty")) return

  const fields = fieldsUnder(stream).filter((input) =>
    !input.classList.contains(TITLE) || stream.templateContent.querySelector("[data-autosave-title-value]"))
  if (!fields.length) return

  event.preventDefault()
  for (const input of fields) {
    if (input.classList.contains(TITLE)) {
      input.dispatchEvent(new CustomEvent("kept-edits:held", { bubbles: true, detail: { stream } }))
      continue
    }
    // A field nobody typed in yet takes the new name, so that Enter does not
    // send back the old one; in a typed one only the reset value changes.
    const incoming = stream.templateContent.querySelector(`input[name="${input.name}"]`)
    if (incoming) input.defaultValue = incoming.defaultValue
    held.push({ row: rowOf(input), html: stream.outerHTML })
  }
})

// Removes what is held for `row` and returns it.
function take(row) {
  const mine = held.filter((stream) => stream.row === row)
  held = held.filter((stream) => stream.row !== row)
  return mine
}

document.addEventListener("inline-edit:closed", (event) => {
  const streams = take(event.target)
  if (streams.length) window.Turbo.renderStreamMessage(streams.map((stream) => stream.html).join(""))
})

document.addEventListener("turbo:load", () => { held = [] })

document.addEventListener("submit", (event) => {
  const form = event.target
  if (!form.matches?.(".inline-form")) return

  sent.set(form, form.querySelector(".inline-form__input").value)
  answered.delete(form)
}, true)

// The field's own save went through: its answer replaces the row, so what was
// held is out of date. A held move is made first, so that the row is replaced
// where it now belongs.
document.addEventListener("turbo:before-fetch-response", (event) => {
  const form = event.target
  const { response } = event.detail.fetchResponse
  if (!sent.has(form) || !response.ok || response.redirected) return

  answered.set(form, sent.get(form))
  const row = rowOf(form)
  for (const { html } of take(row)) {
    const template = document.createElement("template")
    template.innerHTML = html
    const stream = template.content.firstElementChild
    if (stream.getAttribute("action") === "append") {
      document.getElementById(stream.getAttribute("target"))?.append(row)
    }
  }
}, true)

// The task dialogs' frame. A late answer for another dialog (a save that failed
// after its dialog was closed) is not rendered over an open one, nor a failed
// save over a closed one while something is being typed elsewhere: the dialog's
// draft keeps the text.
const typing = () =>
  Boolean(document.activeElement?.matches('input:not([type="radio"], [type="checkbox"]), textarea, [contenteditable="true"]'))

document.addEventListener("turbo:before-frame-render", (event) => {
  if (event.target.id !== DIALOG_FRAME) return
  const current = event.target.querySelector("dialog")
  if (!current) return

  const incoming = event.detail.newFrame.querySelector("dialog")
  const failedSave = incoming?.dataset.taskDraftUnsavedValue === "true"
  const late = current.open ? incoming?.id !== current.id : failedSave && typing()
  if (late) event.detail.render = () => {}
})

// A redirect or an error page for a closed dialog would say "Content missing"
// in place of the open one.
document.addEventListener("turbo:frame-missing", (event) => {
  if (event.target.id === DIALOG_FRAME && event.target.querySelector("dialog[open]")) event.preventDefault()
})
