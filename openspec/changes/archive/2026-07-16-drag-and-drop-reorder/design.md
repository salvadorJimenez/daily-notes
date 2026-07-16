# Design: Drag-and-Drop Reorder (Blocks, Columns, Tasks)

## Technical Approach

The fast-follow to `notes-core` + `boards-core`, both of which shipped append-only ordering. This
change **extends** the already-shipped, twice-reviewed shared infra (`Positionable`,
`PositionRetryable`, `WriteFailureHandling`) used by four models — **without regressing any of
Block/Board/Column/Task's verified append-only creation**. No migration: the existing integer
`position` column and its `(parent_id, position)` UNIQUE index are kept as-is (per proposal, confirmed
below). `Positionable` gains **one** new primitive — `reposition_scope!(ordered_ids)` — that
authoritatively renumbers a sibling scope to a client-supplied order using a **collision-free
two-phase renumber under a `SELECT … FOR UPDATE` row lock**, inside a transaction. Reorder
concurrency is handled by that pessimistic lock, NOT by `PositionRetryable`'s retry-once (which stays
untouched, append-only). Three new reorder endpoints (`BlocksController#reorder`,
`ColumnsController#reorder`, `TasksController#reorder`) accept the ordered id list; cross-column task
drag reuses the **identical** `@task.board.columns.find` same-board guard as the modal move. One new
Stimulus controller (`sortable_controller.js`) wraps SortableJS (vendored via importmap, mirroring the
notes-core PR4 turbo-rails pin) and drives all three lists: it moves the DOM optimistically, sends a
Turbo Stream request, and **reverts the DOM + shows an error banner** on any non-2xx — consistent with
`WriteFailureHandling`/`dialog_controller.js`, never swallowing the failure. The Task Detail modal
`<select>` Column move (boards-core PR3) is untouched as the accessible fallback.

## Architecture Decisions

| # | Decision | Choice | Rejected | Rationale |
|---|----------|--------|----------|-----------|
| 1 | Reordering mechanism | **Integer renumber-in-transaction** — keep the integer `position` column + existing `(parent_id, position)` UNIQUE index, no migration | Fractional/gap-based (`decimal`/`between`) positioning | Fractional needs a column-type migration on 4 tables, breaks the UNIQUE-index semantics, and degrades on repeated inserts (periodic renormalization) — a new failure class on already-shipped infra. Integer renumber preserves the exact index/precedent all 4 models rely on; drift self-heals because every drop rewrites the whole scope to contiguous `0..n-1`. |
| 2 | Avoiding transient UNIQUE collisions | **Two-phase renumber**: (1) one bulk `UPDATE … SET position = -position - 1` parks the whole scope into a disjoint negative range; (2) per-row `UPDATE` assigns final `0..n-1` | Single `position = position ± 1` shift; `DEFERRABLE INITIALLY DEFERRED` constraint | Postgres enforces a **non-deferrable** unique index per-row as each new index tuple is written — a naive shift or AR's per-row saves collide on intermediate state, order-dependently. Phase 1 is injective and lands in a range disjoint from all current (positive) rows → no collision; phase 2 targets positive values that are now all vacant → no collision. **Order-independent and provably safe.** DEFERRABLE was rejected: `add_index unique:true` makes an *index*, not a constraint — deferral would require dropping it and adding a DEFERRABLE UNIQUE *constraint* on blocks+columns+tasks+boards = exactly the migration the proposal avoids. |
| 3 | Reorder concurrency | **Pessimistic `SELECT … FOR UPDATE`** on the affected sibling scope inside the reorder transaction | Extend `PositionRetryable` (retry-once on `RecordNotUnique`); advisory lock on parent | Retry-once fits a **single-row INSERT** race where recomputing `max+1` resolves it. A reorder writes **N rows** to a client-chosen order — a retry would have to recompute the whole order and doesn't address the actual contention (a concurrent reorder). A row lock on exactly the sibling set serializes concurrent reorders deterministically, releases at transaction end, and needs no global lock namespace (advisory locks). `PositionRetryable` stays **unchanged** — append-only creation is not touched. |
| 4 | Cross-column task drag guard | Server-side `@task.board.columns.find(target_column_id)` — **the identical guard** as `TasksController#move_to_selected_column` | Trust the client-sent `column_id`; `board.columns.exists?` boolean | A crafted request can send any `column_id`; the check MUST be server-side on persist. `.find` through the task's OWN board raises `RecordNotFound` (→404) for a foreign-board column even one the user owns — same scoped-lookup guard used everywhere. Reused verbatim so drag and modal move can never diverge. |
| 5 | `Positionable` API shape | One primitive: `reposition_scope!(ordered_ids)` (full ordered id list) | `move_to_position!(index)` / `reorder_before!(sibling)` (relative single-move) | SortableJS naturally yields the *full* post-drop order. A full-order rewrite is **idempotent and self-correcting** (server validates membership, then renumbers authoritatively); a relative single-index move trusts the client's index arithmetic and drifts under concurrent edits. All 4 models get the method for free; **Board simply never calls it** — its append-only behavior is byte-for-byte unchanged, no reorder capability forced on it. |
| 6 | Drag failure UX | Turbo Stream request; SortableJS captures pre-drag order in `onStart`; on any non-2xx → **revert DOM + reveal error banner** | Rely on Turbo redirect; leave optimistic DOM in place | A reorder endpoint must **never** redirect on failure: `fetch()` follows a 302 transparently → the JS sees `ok` → the swallowed-failure bug `WriteFailureHandling` documents. Reorder actions return `head :ok` on success and a non-2xx (`:unprocessable_content`/404) on failure, so the controller reads `response.ok` directly and reverts — mirroring `dialog_controller.js`'s `event.detail.success` check. |

## Data Flow

    block reorder:  drag block ─(SortableJS onEnd)─▸ PATCH /notes/:id/blocks/reorder {ids:[…]}
                    ─▸ blocks#reorder → any_block.reposition_scope!(ids) → head :ok  | 4xx → JS reverts + banner
    column reorder: drag column ─▸ PATCH /boards/:id/columns/reorder {ids:[…]} → columns#reorder → head :ok
    task in-column: drag card  ─▸ PATCH /columns/:id/tasks/reorder {ids:[…]} → tasks#reorder → head :ok
    task x-column:  drag card to other column ─▸ PATCH /tasks/:id/move {column_id, ids:[…of target]}
                    ─▸ tasks#move → board.columns.find(column_id!) [404 if foreign]
                       → txn{ lock target; task.column = target; reposition_scope!(target ids) } → head :ok
    (source column keeps its now-gapped positions — harmless: UNIQUE still holds, append uses max+1)

## Interfaces / Contracts

No migration. `Positionable` gains the primitive (append-only `before_validation`/uniqueness unchanged):

```ruby
module Positionable
  class_methods do
    def positioned_within(parent_association)
      class_attribute :positionable_parent, default: parent_association, instance_writer: false
      validates :position, uniqueness: { scope: :"#{parent_association}_id" }
      before_validation { … unchanged append-only max+1 … }
    end
  end

  # Renumber this record's whole sibling scope to `ordered_ids`. Collision-free
  # two-phase renumber under FOR UPDATE; membership-validated so a crafted id
  # set can't pull in foreign rows (→ RecordNotFound → 404).
  def reposition_scope!(ordered_ids)
    scope = public_send(self.class.positionable_parent)
            .public_send(self.class.model_name.plural)
    self.class.transaction do
      locked = scope.lock.to_a                              # SELECT … FOR UPDATE
      raise ActiveRecord::RecordNotFound unless ordered_ids.map(&:to_i).sort == locked.map(&:id).sort
      scope.update_all("position = -position - 1")          # phase 1: park negative
      ordered_ids.each_with_index { |id, i| scope.where(id: id).update_all(position: i) } # phase 2
    end
  end
end
```

Routes (collection reorder + task member move):

```ruby
resources :notes  { patch 'blocks/reorder',  to: 'blocks#reorder'  } # PATCH /notes/:note_id/blocks/reorder
resources :boards { patch 'columns/reorder', to: 'columns#reorder' } # PATCH /boards/:board_id/columns/reorder
resources :columns{ patch 'tasks/reorder',   to: 'tasks#reorder'   } # PATCH /columns/:column_id/tasks/reorder
resources :tasks  { member { patch :move } }                          # PATCH /tasks/:id/move
```

Controllers: `#reorder` sets the scoped parent (`current_user.notes/boards.find`, `current_user.columns.find`
→ 404 cross-user), calls `reposition_scope!(params[:ids])`, `head :ok`. `TasksController#move` reuses
`move_to_selected_column`'s exact `@task.board.columns.find` guard, then repositions the target scope. Reorder
actions return non-2xx on failure (they do **not** redirect); membership/scoping mismatch → `RecordNotFound`
(404) via `ApplicationController#render_not_found`. importmap: `pin 'sortablejs'`. New `sortable_controller.js`
(targets: list; values: url). Views mount it on `note-editor-blocks`, the board columns row, and each
`column-#{id}-tasks` list, with drag handles; group name shared across columns enables cross-column task drag.

## Testing Strategy

Reorder LOGIC is covered exhaustively at model/request level with **synthetic ordered-id params** — real
drag simulation (fragile) is used ONLY to prove the SortableJS wiring fires the request.

| Layer | What | Approach |
|-------|------|----------|
| Unit | `reposition_scope!`: two-phase collision safety (reverse order, move-to-front/back), membership guard (foreign/missing id → 404), idempotency, `FOR UPDATE` present; Block/Board/Column/Task **append-only regression** unchanged | RSpec model specs |
| Request | Each `#reorder` + `tasks#move` with synthetic `ids[]`: correct final `position`s, cross-user 404, **cross-board `column_id` move → 404 (same guard as modal)**, failure → non-2xx (never redirect/200), source-column gap tolerated | Request specs |
| System | **1–2 per surface only**: prove SortableJS `onEnd` fires the expected PATCH and reverts DOM + shows banner on a stubbed failure — NOT re-testing reorder logic | Capybara/Selenium |
| Perf | Reorder writes bounded by scope size; assert single locked read + phase-1 bulk update (no N+1 read) | Bullet + spec |

## Migration / Rollout

**No migration** (integer approach keeps the existing `position` column + UNIQUE indexes). Additive behind
new reorder routes + the new Stimulus controller. Rollback = revert PR(s), remove the `sortable` mount, revert
`Positionable` to append-only. Append-only creation, `PositionRetryable`, and the modal Column `<select>` move
are untouched. No `db:rollback`.

## Work-Unit Boundaries (best-guess input for sdd-tasks)

Linear chain, mirroring notes-core/boards-core's pure-data-layer PR1. `400-line budget risk: High` — confirm via
sdd-tasks' authoritative forecast.

1. **WU1 reorder-infra** — `Positionable#reposition_scope!` + two-phase/lock, 3 reorder endpoints + routes + `tasks#move` (cross-column guard reuse), model + request specs (synthetic params). **No UI.**
2. **WU2 block-reorder-ui** — `sortablejs` importmap pin + `sortable_controller.js` (revert-on-failure + banner) + mount on note blocks. Depends WU1.
3. **WU3 column-reorder-ui** — mount `sortable` on board columns row. Depends WU2 (controller exists).
4. **WU4 task-reorder-ui** — mount on task lists, within-column + cross-column group; keep modal `<select>` fallback. Depends WU2 (parallelizable with WU3).

Shape: `WU1 → WU2 → {WU3, WU4}`.

## Open Questions

- [ ] Touch/mobile drag scoped out of *tested* support (SortableJS may work, unverified) — confirm mobile need not be first-class this slice (proposal assumption #1).
- [ ] No keyboard reorder for blocks/columns this slice; tasks keep the modal `<select>` as the keyboard path — confirm acceptable a11y posture (proposal assumption #2).
