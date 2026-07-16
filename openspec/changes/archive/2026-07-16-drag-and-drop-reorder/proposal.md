# Proposal: Drag-and-Drop Reorder (Blocks, Columns, Tasks)

## Intent

`notes-core` and `boards-core` both shipped append-only ordering and explicitly
deferred real reordering to this "drag-and-drop fast-follow" (tracked as task #18).
Users can create ordered items but cannot re-sequence them without deleting and
recreating. Success = a user drags a note block, a board column, or a task card to a
new spot (tasks also across columns) and the new order persists on drop. The shared
position-update mechanism (SortableJS + Turbo Stream PATCH) is genuinely common to all
three surfaces, so they ship as one umbrella change delivered as chained PRs.

## Scope

### In Scope
- **Block reorder** within a Note — all 5 types (paragraph/heading/checklist/bulleted_list/table).
- **Column reorder** within a Board.
- **Task reorder** within a Column, AND task move across Columns of the same board via drag.
- **Shared reorder infra**: extend `Positionable` with a reorder/insert mechanism; new `sortable` Stimulus controller wrapping SortableJS; per-surface reorder endpoints persisting via Turbo Stream PATCH.
- **Keep** the Task Detail Column `<select>` move (boards-core PR3, incl. its cross-board guard) as the accessible/keyboard fallback — no boards-core code deleted.

### Out of Scope
- Cross-note block move / cross-board column move — no coherent product concept (blocks belong to one note, columns to one board); no such drag surface exists.
- Multi-select drag; keyboard-driven reorder for blocks/columns (deferred a11y follow-up).
- Touch/mobile drag as a tested, supported path — SortableJS may handle it, but it is untested here (see assumption).

## Capabilities

### New Capabilities
- `drag-reorder`: shared SortableJS `sortable` Stimulus controller, `Positionable` reorder mechanism, and reorder endpoints persisting new positions.

### Modified Capabilities
- `note-editor`: Blocks become drag-reorderable within a Note.
- `board-view`: Columns drag-reorderable; Task cards drag-reorderable within and draggable across Columns.

## Approach

Extend `Positionable` from append-only to support moving a record to an arbitrary
position. **Recommended: integer renumber-in-transaction** — on drop, renumber the affected
sibling scope to a fresh contiguous `0..n` sequence in one transaction, preserving the
existing unique `(parent_id, position)` index and matching the integer/append precedent.
Rejected alternative: fractional/gap-based positions — avoids sibling writes but needs a
column-type migration, breaks the current unique-index semantics, and degrades on repeated
inserts (renormalization). New `sortable` Stimulus controller wraps SortableJS and PATCHes
the new order; server persists and responds with Turbo Streams. Cross-column task drag MUST
reuse the identical `@task.board.columns.find` same-board guard as the modal move. Strict TDD
(RSpec model + request + system specs).

## Affected Areas

| Area | Impact | Description |
|------|--------|-------------|
| `app/models/concerns/positionable.rb` | Modified | Add reorder/insert-at (renumber in transaction) |
| `app/controllers/concerns/position_retryable.rb` | Modified? | Assess: retry-once (append race) likely inapplicable to reorder; may need transaction + row locking instead |
| `app/javascript/controllers/sortable_controller.js` | New | SortableJS wrapper Stimulus controller |
| `app/controllers/{blocks,columns,tasks}_controller.rb` | Modified | Reorder/move-to-position endpoints |
| `app/views/notes/**`, `app/views/boards/**`, partials | Modified | Mount sortable, drag handles, list containers |
| `config/routes.rb` | Modified | Reorder member/collection routes |

## Risks

| Risk | Likelihood | Mitigation |
|------|------------|------------|
| Selenium/Capybara drag simulation is fragile (native drag events) | High | Flag for design: choose drag-sim strategy (pointer vs. event-driven) vs. request-spec coverage of reorder endpoints; honor Strict TDD |
| Transient unique-index collision during in-place renumber | Med | Renumber whole scope atomically in one transaction; assess deferred constraint / two-phase update in design |
| Reorder concurrency differs from append race | Med | Design must decide transaction + row lock vs. reusing `PositionRetryable`; do not assume the append retry applies |
| Cross-column task drag bypasses same-board guard | Med | Reuse identical `@task.board.columns.find` guard as modal move |
| Umbrella scope exceeds 400-line PR budget | High | Defer chaining to sdd-tasks: infra → blocks → columns → tasks slices |

## Rollback Plan

Additive behind new reorder routes and a new Stimulus controller. Rollback = revert the
change's PR(s), remove the `sortable` controller mount, and revert the `Positionable`
reorder method back to append-only. No data migration is required (integer approach keeps
the existing `position` column and index), so no `db:rollback` needed. Existing append-only
creation and the modal Column-select move remain untouched.

## Dependencies

- Archived `notes-core` + `boards-core` on `main`: `Positionable`, `PositionRetryable`, unique `(parent_id, position)` indexes, task cross-board move guard, Turbo Stream render patterns.
- SortableJS (new JS dependency via importmap/vendored).

## Assumptions (need user review)

- **Touch/mobile**: treated as out-of-scope for tested support; SortableJS may work but is unverified. Confirm if mobile drag must be a first-class, tested path.
- **Keyboard a11y**: for tasks, the modal Column `<select>` remains the keyboard path; blocks/columns get no keyboard reorder in this slice. Confirm acceptable.

## Success Criteria

- [ ] User drags a block to a new position within a note; order persists on reload.
- [ ] User drags a column to a new position within a board; order persists.
- [ ] User drags a task within a column and across columns of the same board; position + column persist, cross-board drag is rejected.
- [ ] Task Detail Column `<select>` move still works unchanged.
- [ ] `Positionable` supports arbitrary-position moves without breaking append-only creation or the unique index.
- [ ] Reorder behavior covered by RSpec (model + request + system), Strict TDD; Bullet N+1 clean.
