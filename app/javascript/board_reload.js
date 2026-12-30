// A drag refused because the board changed elsewhere brings the columns and
// cards on screen up to what the server holds, so that the next drag works
// (odd/tasks/data-loss-audit.md H5). Only what differs is moved, added or
// removed; cards and column headers are rendered again with Turbo Streams, so
// kept_edits.js keeps a rename being typed. Composers are never rendered again.
// What holds typed text and was deleted elsewhere stays, outside the drag and
// drop, and says it is gone.
import { explainFailure } from "failed_responses"

// What failed_responses.js reads as "deleted elsewhere".
const GONE = { status: 404, redirected: false }

const COLUMNS = ".board-view__columns-list"
const CARDS = ".column__tasks"

const items = (board) => [...board.querySelectorAll(`${COLUMNS} > [data-id], ${CARDS} > [data-id]`)]

function typedFields(element) {
  return [...element.querySelectorAll(".composer__field, .inline-form__input")].filter((field) => {
    if (field.classList.contains("composer__field")) return field.value.trim() !== ""
    return !field.closest("[hidden]") && (field === document.activeElement || field.value !== field.defaultValue)
  })
}

// Shows why `field`'s text cannot be saved any more.
function sayGone(field) {
  if (!field.classList.contains("composer__field")) {
    return explainFailure(field.form.querySelector("[data-failure-message]"), GONE)
  }

  const composer = field.closest('[data-controller~="composer"]')
  composer.querySelector('[data-composer-target="trigger"]').hidden = true
  composer.querySelector('[data-composer-target="panel"]').hidden = false
  explainFailure(composer.querySelector('[data-composer-target="error"]'), GONE)
}

// Puts `nodes` first in `list`, in order, moving only those out of place.
function arrange(list, nodes) {
  nodes.forEach((node, index) => {
    if (list.children[index] !== node) list.insertBefore(node, list.children[index] || null)
  })
}

const replacement = (current, fresh) =>
  `<turbo-stream action="replace" target="${current.id}"><template>${fresh.outerHTML}</template></turbo-stream>`

// `known` holds the ids on screen when the page was asked for: one that is gone
// since was removed here meanwhile, and one that is new was added here.
function apply(board, fresh, known) {
  const streams = []
  const wanted = new Set(items(fresh).map((item) => item.id))
  // The element on screen for `item`, or a copy of it when it is new here.
  const onScreen = (item) =>
    document.getElementById(item.id) || (known.has(item.id) ? null : document.importNode(item, true))

  const columns = [...fresh.querySelector(COLUMNS).children].map((column) => {
    let current = document.getElementById(column.id)
    if (!current) {
      const empty = column.cloneNode(true)
      empty.querySelector(CARDS).replaceChildren()
      current = onScreen(empty)
    }
    return current && [column, current]
  }).filter(Boolean)
  arrange(board.querySelector(COLUMNS), columns.map(([, current]) => current))

  for (const [column, current] of columns) {
    const cards = [...column.querySelector(CARDS).children].map((card) => {
      const existing = document.getElementById(card.id)
      if (existing) streams.push(replacement(existing, card))
      return onScreen(card)
    }).filter(Boolean)
    arrange(current.querySelector(CARDS), cards)
  }

  const goneElsewhere = (item) => known.has(item.id) && !wanted.has(item.id)
  // Cards before columns: a column that stays for its text keeps its cards' too.
  for (const card of items(board).filter((item) => item.matches(".task-card") && goneElsewhere(item))) {
    const fields = typedFields(card)
    if (!fields.length) {
      card.remove()
      continue
    }
    delete card.dataset.id
    fields.forEach(sayGone)
  }
  for (const column of items(board).filter((item) => item.matches(".column") && goneElsewhere(item))) {
    const fields = typedFields(column)
    if (!fields.length) {
      column.remove()
      continue
    }
    delete column.dataset.id
    board.querySelector("#add-column-affordance").before(column)
    fields.forEach(sayGone)
  }

  for (const [column, current] of columns) {
    const count = current.querySelectorAll(`${CARDS} > [data-id]`).length
    for (const part of column.querySelectorAll(":scope > [data-inline-edit-target]")) {
      const shown = document.getElementById(part.id)
      if (!shown) continue

      // An open rename stays open.
      part.toggleAttribute("hidden", shown.hidden)
      for (const badge of [part, shown].map((element) => element.querySelector(".column__count"))) {
        if (badge) badge.textContent = count
      }
      streams.push(replacement(shown, part))
    }
  }

  window.Turbo.renderStreamMessage(streams.join(""))
}

// True once `board` (the `.board-view` element) shows what the server holds.
export async function reloadBoard(board) {
  const known = new Set(items(board).map((item) => item.id))
  const response = await fetch(board.dataset.url, { headers: { "Accept": "text/html" }, cache: "no-store" })
  if (!response.ok || response.redirected) return false

  const page = new DOMParser().parseFromString(await response.text(), "text/html")
  const fresh = page.getElementById(board.id)
  if (!fresh || !board.isConnected) return false

  // Moving an element takes the focus from it.
  const focused = document.activeElement
  apply(board, fresh, known)
  if (document.activeElement !== focused && board.contains(focused)) focused.focus({ preventScroll: true })
  return true
}
