import { Controller } from "@hotwired/stimulus"
import Sortable from "sortablejs"

// Wraps SortableJS to persist a drag-and-drop reorder against a `#reorder`
// endpoint (design.md "sortable_controller.js wraps SortableJS: optimistic
// DOM move, ... request, REVERT DOM + error banner on non-2xx"). Built here
// for block-reorder (WU2, spec: block-reorder, reorder-persistence) and
// intended to be reused UNMODIFIED by column-reorder (WU3) and
// task-reorder (WU4) — every mount just needs a `list` target of rows
// carrying `data-id`, a `.block-row__handle`-shaped drag handle inside
// each row, and its own `data-sortable-url-value`; this controller has
// zero per-surface (block/column/task) branching.
//
// `forceFallback: true` makes SortableJS drive the drag with its own
// mouse/touch listeners instead of the browser's native HTML5
// Drag-and-Drop API. Chosen deliberately for headless-Selenium
// testability: native HTML5 DnD is not reliably automatable through
// WebDriver (the OS-level DnD semantics browsers expect are not fully
// replicated by synthetic mouse/pointer events), while the fallback mode
// responds correctly to the SAME real mouse events either way —
// functionally identical for the desktop pointer-only interaction this
// change guarantees (block-reorder spec "Block drag reorder is desktop
// pointer-only for this change").
export default class extends Controller {
  static targets = ["list"]
  static values = { url: String }

  connect() {
    this.sortable = Sortable.create(this.listTarget, {
      handle: ".block-row__handle",
      forceFallback: true,
      onStart: () => this.capturePreDragOrder(),
      onEnd: () => this.persist()
    })
  }

  disconnect() {
    this.sortable?.destroy()
  }

  capturePreDragOrder() {
    this.preDragOrder = this.currentIds()
  }

  // Disabled for the duration of the request (re-enabled in `finally`,
  // covering both the success and failure paths) so a second drag can't
  // start while this one is still in flight — without this guard,
  // `capturePreDragOrder()` would overwrite the shared `preDragOrder` with a
  // snapshot that already includes this drag's optimistic DOM move, so a
  // later `revert()` would apply neither the true original order nor the
  // server's actual persisted order.
  async persist() {
    this.sortable.option("disabled", true)

    try {
      const response = await fetch(this.urlValue, {
        method: "PATCH",
        headers: { "X-CSRF-Token": this.csrfToken() },
        body: this.buildBody(this.currentIds())
      })

      // mirrors dialog_controller.js's `event.detail.success` check: a
      // non-2xx response means the reorder was rejected server-side
      // (reorder-persistence spec "The UI reflects confirmed order or
      // reverts on failure") — revert the optimistic DOM move and surface
      // visible feedback instead of leaving a silently-rejected order shown.
      if (!response.ok) this.revert()
    } finally {
      this.sortable.option("disabled", false)
    }
  }

  revert() {
    if (this.preDragOrder) this.applyOrder(this.preDragOrder)
    this.showError()
  }

  currentIds() {
    return Array.from(this.listTarget.children).map((row) => row.dataset.id)
  }

  applyOrder(ids) {
    const rowsById = new Map(Array.from(this.listTarget.children).map((row) => [row.dataset.id, row]))
    ids.forEach((id) => this.listTarget.appendChild(rowsById.get(id)))
  }

  buildBody(ids) {
    const body = new FormData()
    ids.forEach((id) => body.append("ids[]", id))
    return body
  }

  csrfToken() {
    return document.querySelector('meta[name="csrf-token"]')?.content
  }

  showError() {
    const banner = this.element.querySelector(".sortable-error")
    if (banner) banner.hidden = false
  }
}
