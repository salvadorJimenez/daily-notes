# Tasks: Drag-and-Drop Reorder (Blocks, Columns, Tasks)

## Review Workload Forecast

| Field | Value |
|---|---|
| Estimated changed lines | ~1,510 baseline (4 units) — see calibration note below |
| 400-line budget risk | High |
| Chained PRs recommended | Yes |
| Suggested split | PR1 WU1 → PR2 WU2 → {PR3 WU3, PR4 WU4} |
| Delivery strategy | ask-on-risk (resolved: feature-branch-chain, confirmed by branch `sdd/drag-and-drop-reorder-01-infra` off tracker `sdd/drag-and-drop-reorder`) |
| Chain strategy | feature-branch-chain — PR1 (WU1) targets the tracker branch |

Decision needed before apply: No — resolved to feature-branch-chain
Chained PRs recommended: Yes
Chain strategy: feature-branch-chain
400-line budget risk: High

### Suggested Work Units

| Unit | Goal | Likely PR | Focused test command | Runtime harness | Rollback boundary |
|---|---|---|---|---|---|
| 1 | reorder-infra: `Positionable#reposition_scope!` two-phase renumber + row lock + membership guard, Block/Board/Column/Task append-only regression, 4 MODIFICATION delta specs | PR 1 | `bundle exec rspec spec/models/concerns/positionable_spec.rb spec/models/{block,board,column,task}_spec.rb` | N/A — pure model layer, no controller/JS surface exists yet | revert `positionable.rb`'s `reposition_scope!` + its spec + the 4 delta docs; zero UI/route/controller code exists to unwind |
| 2 | block-reorder-ui: SortableJS pin, `sortable_controller.js`, note-editor drag wiring (5 block types), `blocks#reorder` endpoint | PR 2 | `bundle exec rspec spec/requests/blocks_spec.rb` | `bundle exec rspec spec/system/note_editor_reorder_spec.rb` (Capybara/Selenium headless) | revert `sortable_controller.js`, importmap pin, `blocks#reorder` route/action, note-editor view mount — independent of WU3/WU4 |
| 3 | column-reorder-ui: `columns#reorder` endpoint, mount existing `sortable_controller.js` on board columns row | PR 3 | `bundle exec rspec spec/requests/columns_spec.rb` | `bundle exec rspec spec/system/board_view_reorder_spec.rb` (column scenarios) | revert `columns#reorder` route/action + board columns view mount — independent of WU2/WU4 |
| 4 | task-reorder-ui: `tasks#reorder` (within-column) + `tasks#move` (cross-column, guard-reuse), mount `sortable_controller.js` with shared group on task lists | PR 4 | `bundle exec rspec spec/requests/tasks_spec.rb` | `bundle exec rspec spec/system/board_view_reorder_spec.rb` (task scenarios) | revert `tasks#reorder`/`#move` routes/actions + task list view mounts — independent of WU2/WU3 |

**Calibration note (mandatory reading before apply):** notes-core PR1 and boards-core PR1
(both pure data-layer, zero new UI) landed at **~1.1x** their forecast — the project's
established baseline for "cheap" data-layer PRs. **WU1 here does NOT get that same
discount despite also shipping zero new UI.** It carries genuinely higher intrinsic
complexity than either prior PR1: a two-phase collision-free renumber under `SELECT …
FOR UPDATE`, a membership-validation guard that must reject crafted/partial id sets,
multiple RED/GREEN pairs proving correctness under different starting orders (ascending,
reversed, move-to-front, move-to-back) plus the collision-avoidance property specifically,
and exhaustive regression proof that FOUR existing models' (Block/Board/Column/Task)
append-only creation behavior is byte-for-byte unchanged. Baseline estimate for WU1 alone
is already ~500–650 lines (positionable spec ~300–400, model additions ~30, regression
additions across 4 model specs ~50–70, 4 delta spec docs ~90–120) — **at or above the
400-line budget before any multiplier is applied.** Treat WU1 as the single highest-risk
unit in this change, not as a repeat of the cheap-PR1 pattern. WU2–WU4 are Hotwire/Stimulus
UI work and should be calibrated at the project's historical **1.5–3x** UI multiplier
(notes-core PR4/PR5 precedent); WU2 builds the first-time reusable `sortable_controller.js`
and SortableJS/importmap integration (highest UI risk of the three), while WU3 and WU4
reuse that controller unmodified and should trend cheaper per-surface — WU4 stays
elevated because it also carries the cross-column move + guard-reuse regression work.

**Refinement vs. design.md's WU1 boundary:** design.md's Work-Unit Boundaries section
listed all 3 reorder endpoints (`blocks#reorder`, `columns#reorder`, `tasks#reorder`) plus
routes as WU1 scope. This tasks breakdown deliberately narrows WU1 to the `Positionable`
primitive + regression only, and ships each surface's reorder endpoint alongside its own
UI phase (WU2/WU3/WU4) instead. Rationale: an endpoint with no caller sitting dead in PR1
until its UI lands 1–3 PRs later adds review surface without a provable behavior to point
at; shipping endpoint + UI + tests together per phase keeps each PR a complete, independently
verifiable vertical slice. The core architecture (`reposition_scope!`, two-phase lock, guard
reuse, `WriteFailureHandling` response contract) is unchanged from design.md.

**Merge-order note:** WU3 and WU4 are siblings that both branch from WU2's tip (`sortable_controller.js`
must exist first), not a linear WU3→WU4 chain. Merge one into the tracker first, then
retarget/rebase the other onto the tracker before its review.

Ask user: chain strategy (stacked-to-main vs feature-branch-chain vs size-exception) before `sdd-apply`.

## Phase 1 — WU1 reorder-infra (spec: reorder-persistence, block-reorder/column-reorder/task-reorder shared primitive)

- [x] 1.1 [RED] `spec/models/concerns/positionable_spec.rb` — `reposition_scope!(ordered_ids)` renumbers a 4-sibling scope to a given (reversed) order; method doesn't exist yet
- [x] 1.2 [GREEN] `app/models/concerns/positionable.rb` — implement `reposition_scope!`: two-phase renumber (`update_all("position = -position - 1")` bulk park, then per-id `0..n-1` assign) inside a transaction with `scope.lock.to_a` (`SELECT … FOR UPDATE`)
- [x] 1.3 [RED] `spec/models/concerns/positionable_spec.rb` — collision-avoidance: ascending→move-to-front, ascending→move-to-back, and full-reverse orders all land on contiguous `0..n-1` with no transient `RecordNotUnique`
- [x] 1.4 [GREEN] confirm phase-1 park lands in a disjoint negative range before phase-2 positive assignment; fix ordering if a collision surfaces
- [x] 1.5 [RED] `spec/models/concerns/positionable_spec.rb` — membership guard: a partial-scope `ordered_ids` (missing one sibling) or one containing a foreign id raises `ActiveRecord::RecordNotFound`, leaving ALL rows' positions unchanged
- [x] 1.6 [GREEN] `app/models/concerns/positionable.rb` — add `raise ActiveRecord::RecordNotFound unless ordered_ids.map(&:to_i).sort == locked.map(&:id).sort` before any write, inside the same transaction
- [x] 1.7 [RED] `spec/models/concerns/positionable_spec.rb` — `reposition_scope!` acquires `FOR UPDATE` on the sibling scope and is idempotent (calling it twice with the same order produces no further diff)
- [x] 1.8 [GREEN] confirm `scope.lock.to_a` presence and idempotency; no production change expected beyond 1.2/1.6
- [x] 1.9 [RED] `spec/models/{block,board,column,task}_spec.rb` — one new example each: creating a new row via the existing append-only `before_validation` after a `reposition_scope!` call still assigns `max position + 1` with no gaps
- [x] 1.10 [GREEN] confirm `Positionable#positioned_within`'s append-only `before_validation` is untouched (zero production diff expected); run the full pre-existing Block/Board/Column/Task suites **unmodified** as the regression guard — must stay green
- [x] 1.11 [REFACTOR] full WU1 suite green (Positionable reorder + Block/Board/Column/Task regression); `git diff` on the append-only `before_validation` block is empty
- [x] 1.12 [GREEN] `openspec/changes/drag-and-drop-reorder/specs/{notes-data-model,boards-data-model,note-editor,board-view}/spec.md` — write MODIFICATION delta specs (matching boards-core's `app-shell` delta pattern: `## MODIFIED Requirements` + `(Previously: …)` note) correcting each file's stale "no reordering mechanism is in scope" / "append-only" language now that `Positionable` supports reorder; merged into `openspec/specs/` at archive time

## Phase 2 — WU2 block-reorder UI (spec: block-reorder, reorder-persistence)

- [x] 2.1 [RED] `spec/requests/blocks_spec.rb` — `PATCH /notes/:note_id/blocks/reorder` with synthetic `ids[]` renumbers all 5 block types (paragraph/heading/checklist/bulleted_list/table) uniformly; route/action don't exist yet
- [x] 2.2 [GREEN] `config/routes.rb` — `patch 'blocks/reorder', to: 'blocks#reorder'` nested under notes; `app/controllers/blocks_controller.rb#reorder` — scoped `current_user.notes.find(note_id).blocks`, `any_block.reposition_scope!(params[:ids])`, `head :ok`
- [x] 2.3 [RED] `spec/requests/blocks_spec.rb` — cross-user 404 (foreign note's blocks); membership-guard failure returns non-2xx, never redirects
- [x] 2.4 [GREEN] confirm `WriteFailureHandling`-consistent response (`:unprocessable_content`/404, no `redirect_to`)
- [x] 2.5 [GREEN] `config/importmap.rb` — `pin "sortablejs"`
- [x] 2.6 [RED] `spec/system/note_editor_reorder_spec.rb` — dragging a block via SortableJS `onEnd` fires `PATCH .../blocks/reorder`; new order persists on reload
- [x] 2.7 [GREEN] `app/javascript/controllers/sortable_controller.js` — new Stimulus controller (`static targets = ["list"]`, `static values = { url: String }`); `onStart` captures pre-drag order; `onEnd` builds `ids[]` from DOM and `fetch(url, { method: 'PATCH' })`; on non-2xx, reverts DOM to captured order and reveals an error banner (mirrors `dialog_controller.js`'s `event.detail.success` check)
- [x] 2.8 [GREEN] `app/views/notes/**` — mount `sortable_controller.js` on the note-editor blocks list (`data-controller="sortable"`, drag handle on the shared block-row wrapper, not per block-type)
- [x] 2.9 [RED] `spec/system/note_editor_reorder_spec.rb` — stubbed reorder failure (non-2xx) reverts the dragged block to its pre-drag DOM position and shows the error banner
- [x] 2.10 [GREEN] confirm `sortable_controller.js`'s revert-on-failure path (2.7); fix any gap the failure scenario surfaces
- [x] 2.11 [REFACTOR] confirm `sortable_controller.js` has zero block-type-specific branching (uniform across all 5 types via a shared DOM contract); full WU2 suite green

## Phase 3 — WU3 column-reorder UI (spec: column-reorder, reorder-persistence)

- [x] 3.1 [RED] `spec/requests/columns_spec.rb` — `PATCH /boards/:board_id/columns/reorder` with synthetic `ids[]` renumbers columns; route/action don't exist yet
- [x] 3.2 [GREEN] `config/routes.rb` — `patch 'columns/reorder', to: 'columns#reorder'` nested under boards; `app/controllers/columns_controller.rb#reorder` — scoped `current_user.boards.find(board_id).columns`, `any_column.reposition_scope!(params[:ids])`, `head :ok`
- [x] 3.3 [RED] `spec/requests/columns_spec.rb` — cross-user 404; guard failure returns non-2xx, never redirects
- [x] 3.4 [GREEN] confirm `WriteFailureHandling`-consistent response, mirroring 2.4
- [x] 3.5 [RED] `spec/system/board_view_reorder_spec.rb` — dragging a column fires `PATCH .../columns/reorder`, order persists on reload, stubbed failure reverts + shows the banner
- [x] 3.6 [GREEN] `app/views/boards/show.html.erb` / `columns/_column.html.erb` — mount the EXISTING `sortable_controller.js` (unmodified, zero new JS) on the board's columns row with a drag handle
- [x] 3.7 [REFACTOR] confirm `sortable_controller.js` needed zero per-surface changes (`git diff --stat app/javascript/controllers/` between WU2 tip and this PR's tip is empty); full WU3 suite green

## Phase 4 — WU4 task-reorder UI (spec: task-reorder, reorder-persistence)

- [x] 4.1 [RED] `spec/requests/tasks_spec.rb` — `PATCH /columns/:column_id/tasks/reorder` with synthetic `ids[]` renumbers tasks within a column; route/action don't exist yet
- [x] 4.2 [GREEN] `config/routes.rb` — `patch 'tasks/reorder', to: 'tasks#reorder'` nested under columns; `app/controllers/tasks_controller.rb#reorder` — scoped `current_user.columns.find(column_id).tasks`, `any_task.reposition_scope!(params[:ids])`, `head :ok`
- [x] 4.3 [RED] `spec/requests/tasks_spec.rb` — `PATCH /tasks/:id/move` with a crafted `column_id` belonging to another board is rejected (404) via the IDENTICAL `@task.board.columns.find` guard already proven for the modal move (task-detail spec)
- [x] 4.4 [GREEN] `app/controllers/tasks_controller.rb#move` — reuses `move_to_selected_column`'s exact `@task.board.columns.find(params[:column_id])` guard verbatim, then locks the target column, `task.update!(column: target)`, `target.tasks.reposition_scope!(params[:ids])`, all inside one transaction; `resources :tasks { member { patch :move } }` in routes
- [x] 4.5 [RED] `spec/requests/tasks_spec.rb` — successful cross-column move: `column_id` updates AND both source and destination column scopes end contiguous (source keeps its now-gapped positions — asserted as harmless, not renumbered); any failure returns non-2xx, never redirects
- [x] 4.6 [GREEN] confirm the transaction wraps the full move (column reassignment + target renumber) so a mid-failure leaves both columns unchanged
- [x] 4.7 [RED] `spec/requests/tasks_spec.rb` — the Task Detail modal's existing `PATCH /tasks/:id` Column `<select>` move (boards-core PR3) still passes its full existing suite unmodified, confirming drag-move and modal-move are independent paths that both leave the Task and both columns in a valid contiguous state
- [x] 4.8 [GREEN] run boards-core's existing `task-detail` regression suite unmodified — zero production change expected; fix only if a genuine regression surfaces
- [x] 4.9 [RED] `spec/system/board_view_task_reorder_spec.rb` (actual filename; deviation from the task's `board_view_reorder_spec.rb` — a dedicated file was used instead, see apply-progress) — dragging a task within its column fires `PATCH .../tasks/reorder`; dragging a task to an adjacent column of the SAME board fires `PATCH /tasks/:id/move`; a stubbed failure on either reverts DOM + shows the banner
- [x] 4.10 [GREEN] `app/views/columns/_column.html.erb` / `tasks/_task.html.erb` — mount the EXISTING `sortable_controller.js` on each `column-#{id}-tasks` list with a SHARED `group` value across columns (enables cross-column drag), drag handle per task card
- [x] 4.11 [REFACTOR] confirm `sortable_controller.js` needed zero surface-specific changes across all 3 mounts (Block/Column/Task — single shared controller, not 3 near-duplicates); confirm `WriteFailureHandling`-consistent non-redirect failure responses on all 4 reorder/move actions; full WU4 suite green + full drag-and-drop-reorder regression (WU1–WU4) + full notes-core/boards-core regression green. NOTE: `sortable_controller.js` DID need one further, non-task-specific change beyond what 4.11 originally anticipated — `forceFallback: true` -> `false` (native HTML5 drag) plus a `showError()` banner-scoping fix — both real, generic bugfixes discovered while resolving a regression this phase introduced; see apply-progress for the full root-cause investigation.
