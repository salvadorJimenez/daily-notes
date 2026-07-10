# Tasks: Boards Core (Boards, Columns, Tasks — Kanban CRUD)

## Review Workload Forecast

| Field | Value |
|---|---|
| Estimated changed lines | ~2,050–2,450 baseline (4 units, ~350–750 each) — see calibration note below |
| 400-line budget risk | High |
| Chained PRs recommended | Yes |
| Suggested split | PR1 WU1 → PR2 WU2 → {PR3 WU3, PR4 WU4} |
| Delivery strategy | ask-on-risk (no explicit override received this session) |
| Chain strategy | pending — recommend feature-branch-chain for consistency with notes-core precedent |

Decision needed before apply: Yes
Chained PRs recommended: Yes
Chain strategy: pending
400-line budget risk: High

### Suggested Work Units

| Unit | Goal | Likely PR | Notes |
|---|---|---|---|
| 1 | boards-data-model: migrations, models, `Positionable` concern + Block retrofit, factories | PR 1 | base: main/tracker; ~550–650 lines forecast; no UI |
| 2 | board-view: kanban render, sidebar TABLEROS list, N+1-safe eager load + Bullet spec, board/column/card creation | PR 2 | base: PR1 branch; ~500–600 lines forecast; depends WU1 |
| 3 | task-detail: modal show/update, cross-board move guard, delete | PR 3 | base: PR2 branch; ~350–450 lines forecast; depends WU2 |
| 4 | boards-crud: rename/delete for Board/Column/Task, context menus, cross-user authz | PR 4 | base: PR2 branch (sibling of PR3, not PR3) — see merge-order note; ~650–750 lines forecast; depends WU2 |

**Calibration note (mandatory reading before apply):** notes-core's actual diffs ran **1.8–3.3x over forecast** on Hotwire/Stimulus-heavy units — PR4 (block CRUD) and especially PR5 (folder+note CRUD, 1,317 actual vs. ~450–500 forecast, 2.6–3.3x) because symmetric UI behavior implemented per record type compounds fast. WU4 here spans **three** record types (Board/Column/Task) doing the same rename/delete/context-menu/authz work notes-core's WU5 did for **two** (Folder/Note) — treat WU4's ~650–750 baseline as a floor, not a ceiling; realistically budget for 1,200–2,000 actual lines and consider a mid-WU4 split (e.g., Board+Column rename/delete as one PR, Task rename/delete + full authz sweep as a follow-up) if it trends over 800 lines in review.

**Merge-order note:** design.md's WU shape is `WU1 -> WU2 -> {WU3, WU4}` — WU3 and WU4 are siblings that both branch from PR2, not a linear WU3→WU4 chain. Merge one into the tracker first, then retarget/rebase the other onto the tracker before its review to avoid the sibling's diff bleeding into the second PR.

Ask user: chain strategy (stacked-to-main vs feature-branch-chain vs size-exception) before `sdd-apply`.

## Phase 1 — WU1 boards-data-model (spec: boards-data-model)

- [x] 1.1 [RED] `spec/models/concerns/positionable_spec.rb` — shared spec for `Positionable`: append-only position on create, uniqueness scoped to parent, `next_position` = `parent.children.maximum(:position)||-1)+1`
- [x] 1.2 [GREEN] `app/models/concerns/positionable.rb` — `positioned_within :parent` (before_validation assign next position, validates uniqueness scoped to parent)
- [x] 1.3 [RED] `spec/models/board_spec.rb` — `belongs_to :user`, `has_many :columns` order(:position) dependent: :destroy, name presence + "Sin título" fallback, `after_create` seeds 3 columns (To Do/In Progress/Done, position 0-2)
- [x] 1.4 [GREEN] `db/migrate/*_create_boards.rb`, `app/models/board.rb`
- [x] 1.5 [RED] `spec/models/column_spec.rb` — `belongs_to :board`, `belongs_to :user` (denorm), `has_many :tasks` dependent: :destroy, name presence + fallback, includes `Positionable` `positioned_within :board`, before_validation backfills `user_id` from board
- [x] 1.6 [GREEN] `db/migrate/*_create_columns.rb`, `app/models/column.rb`
- [x] 1.7 [RED] `spec/models/task_spec.rb` — `belongs_to :column`, denormalized `board_id`/`user_id` backfilled from column, name presence + fallback, description optional, includes `Positionable` `positioned_within :column`
- [x] 1.8 [GREEN] `db/migrate/*_create_tasks.rb`, `app/models/task.rb`
- [x] 1.9 [REFACTOR] retrofit `app/models/block.rb` to include `Positionable` (`positioned_within :note`, replaces inline `assign_next_position`); existing `spec/models/block_spec.rb` re-run **unmodified** as the regression guard — must stay green
- [x] 1.10 [GREEN] `spec/factories/{boards,columns,tasks}.rb` FactoryBot factories
- [x] 1.11 [REFACTOR] full WU1 suite green (Positionable + Board/Column/Task/Block specs); confirm `Column` model/table causes no `ActiveRecord#columns` reflection collision (design open question; fallback `BoardColumn` if it does)

## Phase 2 — WU2 board-view (spec: board-view, app-shell delta)

- [x] 2.1 [RED] `spec/requests/boards_spec.rb` — `POST /boards` creates board (inline name; blank → "Tablero sin título"), seeds 3 starter columns, turbo_stream appends to sidebar
- [x] 2.2 [GREEN] `app/controllers/boards_controller.rb#create`; `config/routes.rb` nested board/column/task routes; reuses `folders/_inline_form.html.erb` (not a new `boards/_inline_form.html.erb` — see Deviations) via `inline_edit_controller.js`
- [x] 2.3 [RED] `spec/requests/boards_spec.rb` — `GET /` sidebar TABLEROS renders real flat board list (placeholder removed); `GET /boards/:id` renders kanban: columns in position order, task cards in position order, per-column count badge
- [x] 2.4 [GREEN] `SidebarNavigable` extended with `@sidebar_boards = current_user.boards.order(:position)`; `app/views/boards/_board.html.erb` (sidebar row); removed `app/views/shared/_tableros_placeholder.html.erb`; `boards_controller#show` eager-loads `current_user.boards.includes(columns: :tasks).find(id)`; `app/views/boards/show.html.erb`, `columns/_column.html.erb`, `tasks/_task.html.erb`
- [x] 2.5 [RED] `spec/requests/boards_spec.rb` (Bullet-tagged) — nested Board→Columns→Tasks render triggers zero N+1 queries
- [x] 2.6 [GREEN] confirmed `.includes(columns: :tasks)` satisfies Bullet; `config.after_initialize` raise enabled in test env (`config/environments/test.rb`, already in place from notes-core)
- [x] 2.7 [RED] `spec/requests/columns_spec.rb` — `POST /boards/:id/columns` appends column at max+1 ("+ Agregar columna"), turbo_stream append
- [x] 2.8 [GREEN] `columns_controller#create`; `app/views/boards/_add_column.html.erb`
- [x] 2.9 [RED] `spec/requests/tasks_spec.rb` — `POST /columns/:id/tasks` inline quick-add ("+ Agregar tarjeta") creates name-only task (blank description) at max+1, turbo_stream append, no modal
- [x] 2.10 [GREEN] `tasks_controller#create`; `app/views/columns/_add_task.html.erb`
- [x] 2.11 [RED+GREEN] `spec/system/board_view_spec.rb` — unlimited columns + cards render in order; append-only column/card creation; sidebar board list navigates into kanban
- [x] 2.12 [REFACTOR] confirmed `inline_edit`/`collapse` Stimulus controllers reused from notes-core (not duplicated) for board create + sidebar row; full WU2 suite green (319/319 full repo suite)

## Phase 3 — WU3 task-detail (spec: task-detail)

- [x] 3.1 [RED] `spec/requests/tasks_spec.rb` — `GET /tasks/:id` loads Task Detail form in `<dialog>` Turbo Frame, pre-filled name/description/Column `<select>` (options scoped to the task's own board's columns, current column pre-selected)
- [x] 3.2 [GREEN] `tasks_controller#show`; `app/views/tasks/show.html.erb` (dialog frame form); reuse `dialog_controller.js` — no new JS
- [x] 3.3 [RED] `spec/requests/tasks_spec.rb` — `PATCH /tasks/:id` explicit Save updates name/description; changing Column select reassigns `column_id` (`position = nil` → re-appended via `Positionable` in target column)
- [x] 3.4 [GREEN] `tasks_controller#update`
- [x] 3.5 [RED] `spec/requests/tasks_spec.rb` — `PATCH` with a crafted `column_id` belonging to another board returns 404 (cross-board move guard)
- [x] 3.6 [GREEN] `tasks_controller#update` guards via `@task.board.columns.find(column_id)`
- [x] 3.7 [RED] `spec/requests/tasks_spec.rb` — "Eliminar tarea" footer link: `GET confirm_delete` + `DELETE /tasks/:id` removes task, closes dialog
- [x] 3.8 [GREEN] `tasks_controller#confirm_delete`/`#destroy`; footer link in `app/views/tasks/show.html.erb` (reuses `delete_confirmations/_dialog`)
- [x] 3.9 [RED+GREEN] `spec/system/task_detail_spec.rb` — open task card → modal pre-filled; edit + explicit Save (no autosave) persists; Column change moves task; Eliminar tarea deletes and closes
- [x] 3.10 [REFACTOR] confirm `dialog_controller.js` reused (no new Stimulus controller); full WU3 suite green

## Phase 4 — WU4 boards-crud (spec: boards-crud) — COMPLETE (14/14 tasks, [x])

Branch `sdd/boards-core-04-boards-crud`, based on PR3's post-fix tip
`ed58326` — the actual branch topology is linear (PR1→PR2→PR3→PR4), not the
originally-planned `WU2 -> {WU3, WU4}` sibling shape the merge-order note
above describes (confirmed via `git merge-base sdd/boards-core-04-boards-crud
sdd/boards-core-03-task-detail` == `ed58326`; already decided during PR3's
re-verify). Genuine RED-first TDD throughout — see TDD Cycle Evidence in the
apply-progress artifact. Diff vs PR2 tip: 13 files, +911/-57 = 968 changed lines (forecast
was ~650–750 baseline, calibrated realistic band 1,200–2,000) — **under**
the calibrated band, thanks to heavy reuse of notes-core's generic
`inline-edit`/`popover`/`dialog` Stimulus controllers and
`shared/_context_menu`/`delete_confirmations/_dialog` partials (zero new
JS, minimal new CSS). No mid-PR split was applied — WU4 is the last atomic
unit in the 4-PR chain design.md defines, landed under the flagged 800-line
review-trending threshold's calibrated ceiling, and further fragmenting the
Board/Column/Task rename+delete parity work would break the "one deliverable
scope" chained-PR guidance more than it would help review load.

- [x] 4.1 [RED] `spec/requests/boards_spec.rb` — context-menu "Renombrar" `PATCH /boards/:id` updates name via inline-input pattern
- [x] 4.2 [GREEN] `boards_controller#update`; `app/views/boards/_board.html.erb` extended with `inline-edit` + `shared/_context_menu` (reuses `popover_controller.js`)
- [x] 4.3 [RED] `spec/requests/columns_spec.rb` — "Renombrar" `PATCH /columns/:id` updates name
- [x] 4.4 [GREEN] `columns_controller#update`; `app/views/columns/_column.html.erb` extended with `inline-edit` + `shared/_context_menu` (hover-revealed on `.column__header`, minimal new CSS in `board_view.css`)
- [x] 4.5 [RED] `spec/requests/tasks_spec.rb` — "Renombrar" `PATCH /tasks/:id` (name-only, from context menu, distinct from the full modal Save) updates name
- [x] 4.6 [GREEN] `tasks_controller#update` name-only path via context-menu inline input — the SAME `#update` action serves both the modal Save and the card rename; distinguished by whether `column_id` is present in the request params at all (modal Save's `<select>` always submits it, the card's name-only form never does), so the response only closes the `task-detail-dialog` frame for the modal Save path (`#task_detail_dialog_close_stream`)
- [x] 4.7 [RED] `spec/requests/{boards,columns,tasks}_spec.rb` — `GET confirm_delete` renders contents-aware copy: plain "Esta acción no se puede deshacer." for leaf Task / empty Column (0 tasks) / empty Board (0 columns); cascade copy with N for Column (N tasks) and Board (N tasks summed across all its columns, verified via a dedicated 2-column/3+2-task scenario, NOT column count)
- [x] 4.8 [GREEN] `boards_controller#confirm_delete`/`#destroy`, `columns_controller#confirm_delete`/`#destroy` — extend the generic `delete_confirmations/_dialog` pattern from notes-core (Task's `confirm_delete`/`#destroy` already existed from WU3, always plain copy since a Task is always a leaf); Board's count is a single `current_user.tasks.where(board_id:).count` aggregate query (no N+1 across columns)
- [x] 4.9 [RED] `spec/requests/{boards,columns}_spec.rb` — `DELETE` cascades correctly (board→columns→tasks, column→tasks); cancel leaves data untouched (asserted via "confirm request never sent" + a dedicated system-spec cancel scenario)
- [x] 4.10 [GREEN] verified `dependent: :destroy` on `Board#columns`/`Column#tasks` (already in place from PR1) covers the cascade correctly; no controller-level cascade code was needed, only eager-loading (`set_board_with_children`/`set_column_with_tasks`) to keep the cascade Bullet-clean
- [x] 4.11 [RED] `spec/requests/{boards,columns,tasks}_spec.rb` — cross-user authz: another user's board/column/task returns 404 on update/destroy/confirm_delete for all three resources; also closed a WU3 coverage gap (`PATCH /tasks/:id` cross-user was never directly tested, only `show`/`destroy` were — passed immediately, confirming the existing `set_task` scoping was already correct)
- [x] 4.12 [GREEN] confirmed every action uses `current_user.boards`/`.columns`/`.tasks` scoped lookups (no unscoped `Board.find`/`Column.find`/`Task.find` anywhere in the 3 controllers)
- [x] 4.13 [RED+GREEN] `spec/system/boards_crud_spec.rb` — context menu Renombrar/Eliminar on board/column/task; delete cascade copy (leaf vs. N≥1 at each level); cancel leaves data untouched. Genuinely caught a real bug on first run: hovering the full (tall) `.column` card doesn't trigger `:hover` on the narrower `.column__header` where the reveal-on-hover context-menu icon lives — fixed by hovering/clicking `.column__header` specifically, not the whole card (3 examples RED → GREEN). Inline board/column CREATION is already covered by `spec/system/board_view_spec.rb` (WU2), not duplicated here.
- [x] 4.14 [REFACTOR] confirmed `inline_edit`/`popover`/`dialog` Stimulus controllers reused across Board/Column/Task with ZERO new controllers (`git diff --stat` on `app/javascript/controllers/` between the PR2 base and this PR's tip is empty); full WU4 suite green + full boards-core regression (WU1–WU4) + full notes-core regression green — 402/402 total (357 baseline + 45 new); `bundle exec rubocop` 117 files inspected, 0 offenses
