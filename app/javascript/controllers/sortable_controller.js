import { Controller } from "@hotwired/stimulus"
import Sortable from "sortablejs"
import { reloadBoard } from "board_reload"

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
// boards-redesign B2 (spec S1 "el drag and drop no se siente natural", S5
// cards are dragged from "Toda la tarjeta"; mockup
// design/boards-redesign/02-tarjetas-ricas.html) turns the drag into a
// felt one, entirely through mount-level options + two generic mechanisms,
// still with zero per-surface branching:
//
// - WHOLE-ITEM DRAG: `handle` became an OPTIONAL value. A mount that
//   renders a grip (columns, boards/show.html.erb) keeps it via
//   `data-sortable-handle-value`; a mount without one (task cards) makes
//   every item a drag surface. Elements a drag must never start from
//   (task cards: the context menu and the inline rename form) are declared
//   per-mount with `data-sortable-filter-value`; `preventOnFilter: false`
//   keeps those elements' own click/focus behavior fully intact.
// - FEEL: `animation: 150` + the mockup's easing give the ~150ms reflow
//   when the list reorders; `delay` + `delayOnTouchOnly` mean a touch drag
//   starts only after a short hold (moving a finger during the delay past
//   Sortable's `touchStartThreshold` cancels it), so scrolling the board on
//   touch keeps working. Edge auto-scroll is the bundled AutoScroll plugin
//   (on by default, `scroll: true`).
// - DROP PLACEHOLDER: in native mode the dragged item stays in the list
//   wearing SortableJS's `ghostClass` (`sortable-ghost`); board_view.css
//   styles it as the mockup's dashed drop slot (scoped to task cards).
// - LIFTED DRAG PREVIEW (showDragPreview): the native HTML5 drag image is
//   a flat browser snapshot, not the mockup's tilted floating card — a
//   `dragstart` listener on the list target hands the browser a custom
//   image via `setDragImage` instead. It must be registered in connect()
//   because Sortable binds its own `dragstart` handler on the same list
//   element only at `_triggerDragStart` time (first pointerdown) — same-
//   element listeners fire in registration order, so ours runs first and
//   the preview is cloned BEFORE the dragged item gains its ghost classes.
// - UI SYNC AFTER A CROSS-COLUMN MOVE (syncAfterMove): a successful
//   cross-list move changes server-rendered UI the optimistic DOM move
//   leaves stale; the views declare the values (`data-count-badge`,
//   `data-muted-column`) and this controller applies them generically.
//   Empty-column drops need no code: SortableJS's `emptyInsertThreshold`
//   already accepts drops into an empty list, and board_view.css gives the
//   empty task list the mockup's visible drop area.
//
// A 404 means the board changed elsewhere (a card or column added, moved or
// deleted): the move is reverted and the board is brought up to date
// (board_reload.js, odd/tasks/data-loss-audit.md H5). Only items with a
// `data-id` take part: one deleted elsewhere and kept for its typed text has none.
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
// production-correct default, not merely a test-automation choice. B2
// keeps native mode for exactly this reason (the mockup's floating-card
// feel comes from the `setDragImage` preview above, which native mode
// supports; fallback mode would re-open the nested bug).
export default class extends Controller {
  static targets = ["list"]
  static values = { url: String, group: String, handle: String, filter: String }

  connect() {
    // boards-redesign B2: none of the drag motion under
    // prefers-reduced-motion (mockup media query) — the JS-side reflow
    // animation switches off here; board_view.css handles the CSS side.
    const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches

    const options = {
      draggable: ">[data-id]",
      forceFallback: false,
      group: this.hasGroupValue ? this.groupValue : undefined,
      delay: 150,
      delayOnTouchOnly: true,
      animation: reduceMotion ? 0 : 150,
      easing: "cubic-bezier(.2,.8,.2,1)",
      preventOnFilter: false,
      onStart: () => this.capturePreDragOrder(),
      onEnd: (event) => this.persist(event)
    }

    // Absent `handle` value = every item is a drag surface (task cards, B2
    // "Toda la tarjeta"); a mount that must keep a grip sets
    // `data-sortable-handle-value` (columns).
    if (this.hasHandleValue) options.handle = this.handleValue

    // Elements a drag must never start from (task cards: `.context-menu`,
    // `.inline-form` — set in columns/_column.html.erb).
    if (this.hasFilterValue) options.filter = this.filterValue

    // boards-redesign B8: a mount whose element was only TEMPORARILY detached
    // from the document must adopt its surviving instance instead of creating
    // a second one — see `disconnect` for why the instance survives.
    this.sortable = this.existingSortable() || Sortable.create(this.listTarget, options)

    // Registered BEFORE Sortable's own dragstart listener — see the class
    // comment ("LIFTED DRAG PREVIEW").
    this.boundShowDragPreview = (event) => this.showDragPreview(event)
    this.listTarget.addEventListener("dragstart", this.boundShowDragPreview)
  }

  disconnect() {
    this.listTarget?.removeEventListener("dragstart", this.boundShowDragPreview)

    // boards-redesign B8 root cause (spec S8 "no se puede mover de lugar una
    // columna nueva", L10 "no me deja moverlas libremente"): SortableJS
    // reorders by physically lifting the dragged item out of and back into
    // its list (`insertBefore`), so a COLUMN drag momentarily detaches the
    // dragged `.column` — and with it every nested mount inside it (each
    // column's task-level `sortable` mount) — from the document on every
    // insertion. Stimulus disconnects them mid-drag, and a naive destroy
    // here would call `Sortable.destroy()` → `_onDrop()`, whose cleanup
    // nulls SortableJS's MODULE-GLOBAL drag state (`_nulling`), killing the
    // still-in-flight outer column drag: every further `dragover` hits
    // `handleEvent`'s `if (dragEl)` guard and no-ops, so only the swaps
    // before the first insertion survive, no reorder PATCH is ever sent and
    // the column snaps back on reload (verified via instrumented `_onDrop`
    // logging: a null-event `_onDrop()` from the dragged column's nested
    // task mount, mid-drag). Task-card drags never hit this — a card
    // contains no nested sortable mount — which is why only COLUMN drags
    // broke.
    //
    // So: while an OUTER drag is mid-flight, deliberately orphan this
    // instance (its listeners sit on an element outside the document and
    // are inert until the element is re-inserted); `connect` adopts it back
    // via the element's SortableJS expando instead of creating a second one
    // (two instances on one element would double-handle every event).
    // Destroying only when no other drag is mid-flight keeps the normal
    // teardown (Turbo navigation, element removal) unchanged.
    if (this.sortable && Sortable.active && Sortable.active !== this.sortable) {
      this.sortable = null
      return
    }

    this.sortable?.destroy()
    this.sortable = null
  }

  // SortableJS stores each instance on its list element under an enumerable
  // own property named `Sortable<creation timestamp>` (the expando); it is
  // the only observable handle to a previously created instance, and is set
  // to null by `destroy()`. Used by `connect` to adopt the instance that
  // survived a temporary detachment (see `disconnect`).
  existingSortable() {
    const key = Object.keys(this.listTarget).find((key) => key.startsWith("Sortable"))
    return key ? this.listTarget[key] : null
  }

  capturePreDragOrder() {
    this.preDragOrder = this.currentIds()
    this.element.closest(".board-view")?.querySelectorAll(".sortable-error").forEach((banner) => {
      banner.hidden = true
    })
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
      if (response.ok) {
        this.syncAfterMove(event)
      } else {
        this.revert(event)
        if (response.status === 404 && !response.redirected) await this.reload()
      }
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
      // Gone if the reload moved or removed this mount.
      this.sortable?.option("disabled", false)
    }
  }

  async reload() {
    const board = this.element.closest(".board-view")
    const own = this.element.querySelector(":scope > .sortable-error")
    if (!board || !(await reloadBoard(board))) return

    // The mount's column may be gone: the board's own banner says it then.
    const banner = own.isConnected ? own : [...board.querySelectorAll(".sortable-error")].at(-1)
    banner.textContent = banner.dataset.boardChangedMessage
    banner.hidden = false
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
      ? Array.from(event.to.children).map((row) => row.dataset.id).filter(Boolean)
      : this.currentIds()

    const body = new FormData()
    ids.forEach((id) => body.append("ids[]", id))
    if (this.crossList(event)) body.append("column_id", event.to.dataset.columnId)
    return body
  }

  // boards-redesign B2: a successful CROSS-LIST move changes server-rendered
  // UI the optimistic DOM move alone leaves stale — the two columns' task
  // count badges and the moved card's Done-column muted state. Applied only
  // AFTER the server confirms (a failure path goes to `revert()` with the
  // DOM/counts/muted state untouched, so no counter-updates are needed).
  // Every value is declared by the views, not here — no per-surface
  // branching: mounts that never cross lists (no `group`) and lists without
  // the `data-count-badge`/`data-muted-column` attributes are inert.
  // - `data-count-badge` (columns/_column.html.erb): DOM id of that column's
  //   count badge, recounted from the list's tagged children.
  // - `data-muted-column` (columns/_column.html.erb): whether cards in that
  //   column render muted — the SAME rule the initial card render applies
  //   in tasks/_task.html.erb (`data-muted`).
  syncAfterMove(event) {
    for (const list of new Set([event.from, event.to])) {
      const badge = list.dataset.countBadge && document.getElementById(list.dataset.countBadge)
      if (badge) badge.textContent = list.querySelectorAll(":scope > [data-id]").length
    }

    if (event.to.dataset.mutedColumn !== undefined) {
      event.item.dataset.muted = event.to.dataset.mutedColumn
    }
  }

  // boards-redesign B2 (mockup ".floating"): the native HTML5 drag image is
  // a flat, browser-generated snapshot — hand the browser a custom one. A
  // clone of the dragged item is parked off-screen and passed to
  // `setDragImage`; board_view.css tilts and lifts it. The clone is taken
  // BEFORE Sortable adds its ghost/placeholder classes (this listener runs
  // first — see connect()), so the preview shows the intact card. The
  // browser renders the element for the whole drag session; `dragend`
  // always fires after the drop (even a cancelled one), so removing on
  // `dragend` covers every ending.
  showDragPreview(event) {
    // Nested mounts: a dragstart inside a nested list (a task card inside a
    // column) BUBBLES through this mount's list target too — the SAME event
    // object passes this instance's listener AND an outer mount's. The drag
    // belongs to the DEEPEST list containing the event target (the one
    // SortableJS claims — inner listeners run first during bubbling), so a
    // mount skips any drag whose owning list is not its own, or a card drag
    // would preview both the card and its column.
    if (event.target.closest('[data-sortable-target="list"]') !== this.listTarget) return

    const item = Array.from(this.listTarget.children).find((child) => child.contains(event.target))
    if (!item || !event.dataTransfer || !event.dataTransfer.setDragImage) return

    const rect = item.getBoundingClientRect()
    const preview = item.cloneNode(true)
    // The preview is inert: no ids (a stale clone must never make scoped
    // queries ambiguous) and no `data-*` attributes — no Stimulus controller
    // may connect inside it, and it must never surface in `data-id`-based
    // enumerations (e.g. a column preview clone carrying its nested task
    // cards). `data-muted` is style only and stays: without it a Done card
    // would be previewed as overdue.
    preview.removeAttribute("id")
    for (const el of [preview, ...preview.querySelectorAll("*")]) {
      for (const attr of Array.from(el.attributes)) {
        if (attr.name === "id" || (attr.name.startsWith("data-") && attr.name !== "data-muted")) {
          el.removeAttribute(attr.name)
        }
      }
    }
    preview.classList.remove("sortable-chosen", "sortable-ghost", "sortable-drag")
    preview.classList.add("sortable-drag-preview")
    preview.setAttribute("aria-hidden", "true")
    // The clone leaves the list's layout context (it hangs off <body>), so
    // pin the dragged item's width — block content would otherwise fill the
    // page width and wrap differently than the real card.
    preview.style.width = `${rect.width}px`
    document.body.appendChild(preview)

    try {
      event.dataTransfer.setDragImage(preview, event.clientX - rect.left, event.clientY - rect.top)
    } catch {
      // Some engines reject setDragImage on a synthetic/restricted
      // dataTransfer — the browser's default image remains the fallback.
    }

    document.addEventListener("dragend", () => preview.remove(), { once: true })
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
      .filter(Boolean)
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
  // banner was already a direct child, so this was already a no-op there).
  showError() {
    const banner = this.element.querySelector(":scope > .sortable-error")
    if (!banner) return

    // A reload may have changed the text of an earlier refusal.
    banner.textContent = banner.dataset.failedMessage ||= banner.textContent.trim()
    banner.hidden = false
  }
}
