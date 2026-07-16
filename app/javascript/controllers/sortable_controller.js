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
// `forceFallback: false` (native HTML5 Drag-and-Drop, the SortableJS
// default) — NOT `true`. WU2/WU3 originally chose `forceFallback: true`
// deliberately for headless-Selenium testability, on the assumption that
// native HTML5 DnD isn't reliably automatable through WebDriver while
// fallback mode's own mouse/touch-driven dragging responds correctly to
// the same real mouse events either way. That testability tradeoff was
// real (see `spec/support/native_drag_helper.rb` for how system specs
// now drive native mode instead — the Actions API genuinely cannot
// trigger it), but `forceFallback: true` turned out to have a genuine
// PRODUCTION correctness cost WU4 (task-reorder-ui) exposed: mounting a
// per-column task-level Sortable NESTED inside the board's column-level
// Sortable made a real column drag's `end` event never fire whenever
// forceFallback's fallback code path was active (its floating "ghost"
// clone + shared `_emulateDragOver` polling interact badly across nested
// Sortable instances — confirmed via direct instrumentation: `start`
// fired, `end` never did, leaving a stray un-cleaned-up ghost element).
// Native HTML5 drag mode does not share that fallback code path at all
// and does not reproduce the bug (verified: no `sortable-fallback` clone
// is ever created, `end` fires reliably on the correct instance every
// time, even with a nested Sortable present) — so this is the
// production-correct default, not merely a test-automation choice.
export default class extends Controller {
  static targets = ["list"]
  static values = { url: String, group: String }

  connect() {
    this.sortable = Sortable.create(this.listTarget, {
      handle: ".block-row__handle",
      forceFallback: false,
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
    } catch {
      // `fetch()` itself REJECTS on a network-level failure (connection
      // drop, tab losing connectivity mid-drag) — distinct from a resolved
      // non-2xx response above. Treat it the same way: revert the
      // optimistic DOM move and show the same error banner, instead of
      // letting the exception propagate past this method and leaving an
      // unpersisted reorder on screen with no visible feedback until a
      // future reload silently discards it.
      this.revert(event)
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

  // `forceFallback: true` mode (used until this file switched to native
  // HTML5 drag, see the class-level comment) always appended its own
  // floating "fallback" ghost — a `cloneNode(true)` of the dragged row —
  // as a REAL DOM child carrying the SAME `data-id` as the row it cloned,
  // which corrupted `currentIds()`/`preDragOrder` with a phantom
  // duplicate unless filtered out (originally fixed here as a genuine
  // WU4 bugfix, see git history for the full investigation). Native HTML5
  // drag mode does NOT append this ghost element at all (the browser
  // renders its own native drag image instead, never inserted into the
  // DOM) — this filter is a defensive no-op under the current
  // `forceFallback: false` config, kept in case that ever changes again.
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

  // `:scope > .sortable-error` (a DIRECT child only), not a deep
  // `querySelector(".sortable-error")` — every mount renders its own
  // banner as a direct child of its `data-controller="sortable"` element
  // (see block/column/task views), but WU4 (task-reorder-ui) nested a
  // COLUMN's own controller subtree around a per-column task-level mount
  // that carries ITS OWN `.sortable-error` banner deeper inside the same
  // subtree. An unscoped deep query matches whichever banner comes FIRST
  // in document order among ALL descendants — silently showing an
  // unrelated nested banner (e.g. a task's "No se pudo mover la tarea")
  // instead of the column's own "No se pudo reordenar" on a genuine
  // column-reorder failure. Scoping to a direct child fixes this for
  // every mount, including the pre-WU4 block/column ones (where the
  // banner was already a direct child, so this is a no-op there).
  showError() {
    const banner = this.element.querySelector(":scope > .sortable-error")
    if (banner) banner.hidden = false
  }
}
