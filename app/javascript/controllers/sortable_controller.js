import { Controller } from "@hotwired/stimulus"
import Sortable from "sortablejs"

// Wraps SortableJS to persist a drag-and-drop reorder against a `#reorder`
// endpoint (design.md "sortable_controller.js wraps SortableJS: optimistic
// DOM move, ... request, REVERT DOM + error banner on non-2xx"). Built here
// for block-reorder (WU2, spec: block-reorder, reorder-persistence) and
// reused UNMODIFIED (zero behavior change) by column-reorder (WU3) — every
// single-list mount just needs a `list` target of rows carrying `data-id`,
// a `.block-row__handle`-shaped drag handle inside each row, and its own
// `data-sortable-url-value`; this controller has zero per-surface
// (block/column/task) branching.
//
// task-reorder (WU4, spec: task-reorder "Tasks are drag-movable across
// columns of the same board") is the first mount that needs a SHARED
// `group` value across several list instances, enabling a drag to cross
// from one mounted list into another — generic SortableJS group support,
// not task-specific code. When no `data-sortable-group-value` is set
// (block/column mounts), `group` stays `undefined`, and a list can never
// receive drops from elsewhere — identical to the pre-WU4 behavior.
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
  static values = { url: String, group: String }

  connect() {
    this.sortable = Sortable.create(this.listTarget, {
      handle: ".block-row__handle",
      forceFallback: true,
      group: this.hasGroupValue ? this.groupValue : undefined,
      onStart: () => this.capturePreDragOrder(),
      onEnd: (event) => this.persist(event)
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
  async persist(event) {
    this.sortable.option("disabled", true)

    try {
      const response = await fetch(this.requestUrl(event), {
        method: "PATCH",
        headers: { "X-CSRF-Token": this.csrfToken() },
        body: this.buildBody(event)
      })

      // mirrors dialog_controller.js's `event.detail.success` check: a
      // non-2xx response means the reorder was rejected server-side
      // (reorder-persistence spec "The UI reflects confirmed order or
      // reverts on failure") — revert the optimistic DOM move and surface
      // visible feedback instead of leaving a silently-rejected order shown.
      if (!response.ok) this.revert(event)
    } finally {
      this.sortable.option("disabled", false)
    }
  }

  // SortableJS only fires `onEnd` on the SOURCE list's Sortable instance —
  // the one active for the whole drag session — even when the item was
  // dropped into a DIFFERENT list (confirmed against the vendored
  // `_onDrop` implementation: the `end` event is always dispatched with
  // `sortable: this`, `this` being the instance that started the drag).
  // `event.to` is still that destination list's real DOM element, so
  // `event.from !== event.to` reliably tells a genuine cross-list move
  // (only possible for mounts sharing a `group`) apart from a same-list
  // reorder — block/column mounts never configure a `group`, so this is
  // always `false` there and every branch below collapses back to the
  // original single-list behavior.
  crossList(event) {
    return event.from !== event.to
  }

  // A cross-list move targets a DIFFERENT endpoint than a same-list
  // reorder (task-reorder spec: `PATCH /tasks/:id/move`, item-specific —
  // not a single per-mount URL). The dragged row itself carries
  // `data-move-url` (set per-row, e.g. `tasks/_task.html.erb`) for this;
  // rows that never need to leave their list (blocks, columns) simply
  // don't render that attribute, since `crossList` can never be true there.
  requestUrl(event) {
    return this.crossList(event) ? event.item.dataset.moveUrl : this.urlValue
  }

  buildBody(event) {
    const ids = this.crossList(event)
      ? Array.from(event.to.children).map((row) => row.dataset.id)
      : this.currentIds()

    const body = new FormData()
    ids.forEach((id) => body.append("ids[]", id))
    if (this.crossList(event)) body.append("column_id", event.to.dataset.columnId)
    return body
  }

  // On a same-list revert, `movedItem` is already among `this.listTarget`'s
  // children (it never left), so this behaves exactly like the pre-WU4
  // single-argument `applyOrder(ids)`. On a cross-list revert, `movedItem`
  // currently lives inside `event.to`'s DOM subtree instead — appending it
  // (via `applyOrder`, below) physically moves it back into `this.listTarget`
  // (the browser detaches a node from its old parent automatically), which
  // also restores `event.to`'s remaining children to their original order
  // since nothing else about that list was touched.
  revert(event) {
    if (this.preDragOrder) this.applyOrder(this.preDragOrder, event.item)
    this.showError()
  }

  // `forceFallback` mode (every mount here) always appends its own
  // floating "fallback" ghost — a `cloneNode(true)` of the dragged row
  // that visually follows the cursor — as a REAL DOM child of the list it
  // started in (`fallbackOnBody` defaults `false`), carrying the SAME
  // `data-id` as the row it clones. Left unfiltered, `currentIds()` reads
  // a phantom duplicate `data-id` into `preDragOrder`/a same-list
  // `ids[]`. This was already true for block/column (WU2/WU3): it went
  // unnoticed there only because their own revert-test fixtures happened
  // to drag the LAST-positioned sibling, which makes the duplicate a
  // harmless no-op by coincidence (the redundant re-append lands the
  // dragged row exactly where it already was) — task-reorder's own
  // revert scenario exposed the same latent bug for real by dragging the
  // FIRST-positioned sibling instead, where the redundant re-append
  // wrongly bumps it back to the end. `sortable-fallback` is SortableJS's
  // own marker class for exactly this floating clone (`fallbackClass`,
  // never customized here) — filtering it out fixes the root cause for
  // all three mounts, not just tasks, without touching the append-only
  // membership guard's own request contract.
  currentIds() {
    return Array.from(this.listTarget.children)
      .filter((row) => !row.classList.contains("sortable-fallback"))
      .map((row) => row.dataset.id)
  }

  applyOrder(ids, movedItem = null) {
    const rows = Array.from(this.listTarget.children).filter((row) => !row.classList.contains("sortable-fallback"))
    if (movedItem && !rows.includes(movedItem)) rows.push(movedItem)

    const rowsById = new Map(rows.map((row) => [row.dataset.id, row]))
    ids.forEach((id) => this.listTarget.appendChild(rowsById.get(id)))
  }

  csrfToken() {
    return document.querySelector('meta[name="csrf-token"]')?.content
  }

  showError() {
    const banner = this.element.querySelector(".sortable-error")
    if (banner) banner.hidden = false
  }
}
