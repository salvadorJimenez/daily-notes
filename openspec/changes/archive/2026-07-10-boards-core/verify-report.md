# Verification Report — boards-core (PR1: WU1 boards-data-model)

**Branch**: `sdd/boards-core-01-data-model` off tracker `sdd/boards-core` off `main` (which includes the fully-merged `notes-core` change)
**HEAD**: `8fbbc65` — confirmed via `git log main..HEAD --oneline` (9 commits ahead of the tracker branch `sdd/boards-core`, matching apply-progress's claim)
**Mode**: Strict TDD
**Verdict**: **PASS** — 0 CRITICAL, 0 WARNING, 1 SUGGESTION.

## Completeness

| Metric | Value |
|---|---|
| Tasks total (Phase 1, WU1 boards-data-model) | 11, plus 1 documented addition (`User` has_many) |
| Tasks complete | 11/11 `[x]` on disk in `tasks.md`, all confirmed against real code (not just checked off) |
| Tasks incomplete | 0 |
| `tasks.md` working-tree state | Clean — `git status --short openspec/changes/boards-core/tasks.md` shows no diff |

## Build & Tests Execution (fresh run, not trusted from apply-progress)

**Tests**: ✅ 295/295 passed (clean rerun, no flake)
```text
$ bin/rspec
...................................................................................................................................................................................................................................................................................................
Finished in 17.67 seconds (files took 0.60163 seconds to load)
295 examples, 0 failures
```
Matches apply-progress's claimed figure exactly, and includes every pre-existing `notes-core` regression spec staying green.

**Rubocop**: ✅ 106 files inspected, 0 offenses.
```text
$ bundle exec rubocop
Inspecting 106 files
..........................................................................................................
106 files inspected, no offenses detected
```
Matches apply-progress's claim exactly.

## Scope Discipline

`git diff main --stat -- app/controllers app/views app/javascript config/routes.rb` → **empty**. Zero controller/view/JS/route files touched. This PR is genuinely pure data-model: 3 migrations, 3 models, 1 new concern, 1 `Block` retrofit, factories, and model specs only — matching WU1's design.md boundary ("No UI. Does NOT touch controllers/views/routes — that's WU2.").

## Highest-Risk Item: `Positionable` retrofit of `Block` (independently re-verified, not trusted from claim)

The apply agent's claim was that `spec/models/block_spec.rb` was left byte-for-byte unmodified and stayed 12/12 green after `Block` switched from an inline `assign_next_position`/uniqueness implementation to `include Positionable`. Verified directly, not by trusting the report:

1. **Spec file diff**: `git diff main -- spec/models/block_spec.rb` → **zero diff, exit 0**. Confirmed byte-for-byte unmodified.
2. **Fresh, independent test run**: `bin/rspec spec/models/block_spec.rb` → **12/12 green** (`0.09673 seconds`), run fresh in this session, not reused from the apply report.
3. **Behavioral equivalence read directly, side by side**:
   - `git show main:app/models/block.rb` (before) has `validates :position, uniqueness: { scope: :note_id }`, `before_validation :assign_next_position` → `next_position_for_note` returns `0` if no `note`, else `(note.blocks.maximum(:position) || -1) + 1`.
   - `app/models/block.rb` (after) has `include Positionable; positioned_within :note`, which generates `validates :position, uniqueness: scope: :note_id` plus a `before_validation` block: `next if position.present?`; `parent ? (parent.blocks.maximum(:position) || -1) + 1 : 0`. Identical arithmetic, identical uniqueness scope.
   - One structural difference found and checked: callback **registration order** changed. Before: `assign_user_from_note` registered first, `assign_next_position` second. After: `positioned_within :note` (line 37, registers the anonymous position-assignment block) is declared *before* `before_validation :assign_user_from_note` (line 40) — so position-assignment now runs before user-assignment. Confirmed this reordering has **no functional impact**: position computation depends only on `note` (already present on the record before any callback runs), never on `user`, so the two callbacks have no data dependency on each other regardless of order.
4. **`Positionable`'s genericity read directly**: `app/models/concerns/positionable.rb` parameterizes the parent association purely by symbol (`positioned_within(parent_association)`), and derives the sibling collection dynamically via `self.class.model_name.plural` (e.g. `Column.model_name.plural` => `"columns"`, matching `board.columns`; `Task.model_name.plural` => `"tasks"`, matching `column.tasks`; `Block.model_name.plural` => `"blocks"`, matching `note.blocks`). No hardcoded model/association names anywhere in the concern — genuinely generic, not copy-pasted-and-renamed. Confirmed further by `spec/models/concerns/positionable_spec.rb`, which exercises the concern against a throwaway `PositionableSpecParent`/`PositionableSpecChild` pair (unrelated to Board/Column/Task/Note), proving the contract holds independent of any specific domain model.

**Conclusion**: the retrofit claim is fully verified as true — this is a genuine, behavior-preserving refactor of already-shipped, already-verified `notes-core` code, not a claim taken on faith.

## Denormalization callbacks (`Column`/`Task`) — verified real, not caller-assigned

- `app/models/column.rb`: `before_validation :assign_user_from_board` → `self.user ||= board&.user`. Genuinely auto-populates `user_id` from the parent `Board` on save; no caller is required to pass `user:` explicitly (mirrors `Note#assign_user_from_folder` from `notes-core`, confirmed structurally identical pattern).
- `app/models/task.rb`: `before_validation :assign_board_and_user_from_column` → `self.board ||= column&.board; self.user ||= column&.user`. Same auto-populate pattern for both denormalized FKs.
- Confirmed via `spec/models/column_spec.rb`/`spec/models/task_spec.rb`'s "denormalized ... scoping" describe blocks and the spec.md scenario "Task inherits board_id and user_id from its column" — these are genuinely exercised at runtime (part of the 295/295 green run), not merely declared.

## Cascade delete chain (Board→Columns→Tasks) — verified via real spec, not asserted

`spec/models/board_spec.rb:70-79` ("cascade destroy"): creates a Board (which seeds 3 columns via `after_create`), adds 2 Tasks to the first column, then asserts `expect { board.destroy }.to change(Column, :count).by(-3).and change(Task, :count).by(-2)`. This is a real 2-level cascade assertion (Board→3 Columns, Columns→2 Tasks), not a single-level check. `spec/models/column_spec.rb:110-119` separately asserts a 1-level cascade (Column→3 Tasks) in isolation. Both ran green in the fresh full-suite execution above. `dependent: :destroy` is present on both `Board#columns` (`board.rb:28`) and `Column#tasks` (`column.rb:32`).

## `Column`/`ActiveRecord#columns` collision check — independently re-run, not trusted from claim

Re-ran the check live via `bin/rails runner`, not just read the apply-progress claim:
```text
Board#columns instance method defined?: Board::GeneratedAssociationMethods
Column.columns.class: Array
Column.columns.first.class: ActiveRecord::ConnectionAdapters::PostgreSQL::Column
Board.new.columns.class (association): Column::ActiveRecord_Associations_CollectionProxy
Column respond_to class method .columns (AR reflection): true
```
Confirms the claim precisely: `Board#columns` is an **instance-level** `has_many` association method (defined on `Board::GeneratedAssociationMethods`, returns a `CollectionProxy` of `Column` records) — completely distinct from `Column.columns` (Rails' **class-level** schema-reflection method on the `Column` model itself, returns an `Array` of `ActiveRecord::ConnectionAdapters::PostgreSQL::Column` metadata objects). Different receiver, different level (instance vs. class), different return type — genuinely no collision. No `BoardColumn` fallback needed; design.md's open question is resolved.

## User-scoped access — verified via real cross-user test, not merely declared

`spec/models/user_spec.rb:46-57` ("exposes a user-scoped lookup chain for boards authorization") mirrors the `notes-core` `user_spec.rb` pattern exactly: creates a `user` and a separate `other_user`, builds a Board→Column→Task chain owned by `other_user`, then asserts `user.boards`/`.columns`/`.tasks` are all empty **and** `other_user.tasks` `contain_exactly(task)`. This genuinely exercises the scoped-lookup chain end-to-end at the model/association layer (the layer this PR owns), not a mock. The full HTTP-layer 404-on-cross-user-access scenario from `specs/boards-data-model/spec.md`'s "User-scoped data access" requirement is controller-level and correctly out of scope for this PR (no controllers exist yet — WU2+); this is expected incremental spec coverage across the WU chain, consistent with the `notes-core` precedent (e.g. PR3's spec compliance matrix explicitly deferred non-yet-built scenarios to named future tasks). Not a gap in this PR.

## Spec Compliance Matrix (`specs/boards-data-model/spec.md` — data-model-layer scope only; controller-level 404 scenario correctly deferred)

| Requirement | Scenario | Test | Result |
|---|---|---|---|
| Board ownership and column collection | Board without a name is invalid | `board_spec.rb` "validations" | ✅ COMPLIANT |
| Board ownership and column collection | Deleting a board deletes its columns and tasks | `board_spec.rb` "cascade destroy" | ✅ COMPLIANT |
| Column belongs to a board and owns tasks | Column without a name is invalid | `column_spec.rb` "validations" | ✅ COMPLIANT |
| Column belongs to a board and owns tasks | Deleting a column deletes its tasks | `column_spec.rb` "cascade destroy" | ✅ COMPLIANT |
| Task belongs to a column | Task without a name is invalid | `task_spec.rb` "validations" | ✅ COMPLIANT |
| Task belongs to a column | Task with a blank description is valid | `task_spec.rb` "description" | ✅ COMPLIANT |
| Task completion is column-based, not a status field | Task schema has no completion field | `task_spec.rb` "no completion field" — `task.attributes.keys` excludes `status`/`done`/`completed` | ✅ COMPLIANT |
| Column position ordering and uniqueness | Two columns in same board cannot share a position | `column_spec.rb` / `positionable_spec.rb` uniqueness examples | ✅ COMPLIANT |
| Column position ordering and uniqueness | New column appends at the end | `column_spec.rb` / `positionable_spec.rb` append-only examples | ✅ COMPLIANT |
| Task position ordering and uniqueness | Two tasks in same column cannot share a position | `task_spec.rb` uniqueness example | ✅ COMPLIANT |
| Task position ordering and uniqueness | New task appends at the end | `task_spec.rb` append example | ✅ COMPLIANT |
| Denormalized board and user scoping on Task | Task inherits board_id and user_id from its column | `task_spec.rb` "denormalized ... scoping" | ✅ COMPLIANT |
| User-scoped data access | User cannot access another user's board | `user_spec.rb` "exposes a user-scoped lookup chain" (model/association layer) | ⏭ PARTIAL — model-layer scoping compliant and tested; the HTTP-layer 404 half of this scenario requires controllers, correctly deferred to WU2+ |

**Compliance summary**: 12/12 in-scope-for-this-PR requirements compliant with passing runtime tests. The 13th requirement's controller-level half is correctly out of scope (no controllers exist in WU1) and traceable to WU2.

## Correctness (Static Evidence)

| Task | Status | Notes |
|---|---|---|
| 1.1/1.2 `Positionable` concern | ✅ Implemented | Generic, parameterized via symbol + `model_name.plural`, isolated spec against a throwaway model pair |
| 1.3/1.4 `Board` | ✅ Implemented | `belongs_to :user`, `has_many :columns` ordered/cascade, name presence + fallback, `after_create` seeds 3 columns at positions 0-2 |
| 1.5/1.6 `Column` | ✅ Implemented | `belongs_to :board`/`:user` (denorm), `has_many :tasks` cascade, `Positionable` scoped to `:board`, `assign_user_from_board` |
| 1.7/1.8 `Task` | ✅ Implemented | `belongs_to :column`/`:board`/`:user` (2x denorm), `Positionable` scoped to `:column`, `assign_board_and_user_from_column`, no completion field |
| 1.9 `Block` retrofit | ✅ Implemented, independently re-verified | See "Highest-Risk Item" section above |
| 1.10 Factories | ✅ Implemented | `spec/factories/{boards,columns,tasks}.rb`, sequence-named, matching existing style |
| 1.11 Full suite green + `Column` collision check | ✅ Implemented, independently re-verified | See "Collision check" section above |
| (Addition) `User` has_many | ✅ Implemented | `user.rb:35-37`, all `dependent: :destroy`, covered by 2 new `user_spec.rb` examples |

## Coherence (Design)

| Decision | Followed? | Notes |
|---|---|---|
| #1 Denormalized `user_id`/`board_id`, write-once via `before_validation` from parent | ✅ Yes | Confirmed on `Column` and `Task`, verified above |
| #2 `Positionable` concern extraction + `Block` retrofit (3rd consumer = DRY tipping point) | ✅ Yes | Confirmed genuinely generic, behavior-preserving on `Block` |
| #3 No `status`/`done` column on `Task` | ✅ Yes | `task_spec.rb` "no completion field" passes; schema confirmed via migration read |
| #6 Board `after_create` seeds 3 default columns | ✅ Yes | `board_spec.rb` seed-columns examples pass, positions 0-2 |
| #7 `Column`/`.columns` reflection — no collision, no `BoardColumn` fallback needed | ✅ Yes | Independently re-run and confirmed above |
| Work-Unit Boundary: WU1 = data-model only, no UI | ✅ Yes | Confirmed via `git diff main --stat -- app/controllers app/views app/javascript config/routes.rb` → empty |

## Standing Conventions Re-Check

- **FactoryBot**: `spec/factories/{boards,columns,tasks}.rb` present, sequence-named, matching the `folders`/`notes`/`blocks` factory style already established in `notes-core`.
- **Bullet N+1 safety**: not applicable to this PR (no controller queries introduced yet); full suite runs with `Bullet.raise = true` active and green regardless.
- **Scope discipline**: confirmed above — zero controller/view/JS/route files touched.
- **Migrations mirror `notes-core`'s pattern**: `boards` migration structurally mirrors `folders` (non-unique `[user_id, position]` index, `Board` has no `Positionable`); `columns`/`tasks` migrations both carry a unique `[parent_id, position]` index enforcing the `Positionable` uniqueness constraint at the DB layer, not just the model layer.

## TDD Compliance

| Check | Result | Details |
|---|---|---|
| TDD Evidence reported | ✅ | Full TDD Cycle Evidence table present in apply-progress for all 11 tasks + the `User` addition |
| All tasks have tests | ✅ | 11/11 |
| RED confirmed (tests exist) | ✅ | `positionable_spec.rb`, `board_spec.rb`, `column_spec.rb`, `task_spec.rb`, `user_spec.rb` all exist with the claimed examples |
| GREEN confirmed (tests pass) | ✅ | 295/295 on fresh independent execution |
| Triangulation adequate | ✅ | `positionable_spec.rb` has 4 distinct cases (append x2, uniqueness x2); `task_spec.rb` has 17 examples across validations/denorm/positioning/no-completion-field |
| Safety Net for modified files | ✅ | `spec/models/block_spec.rb` (unmodified, 12-example baseline) and `spec/models/user_spec.rb` (12-example pre-existing baseline) both re-run and green after their respective changes |

**TDD Compliance**: 6/6 checks passed

## Issues

### CRITICAL
None.

### WARNING
None.

### SUGGESTION
1. The `Positionable` retrofit reorders `Block`'s `before_validation` callback registration (position-assignment now runs before user-assignment, previously the reverse). Confirmed to have zero functional impact (position computation has no dependency on `user`), but worth a one-line note in `design.md` or a code comment if a future consumer of `Positionable` ever needs a callback to run strictly before position assignment — the concern's `before_validation` registers at the point `positioned_within` is called in the class body, so ordering relative to other `before_validation` calls is caller-controlled, not concern-enforced. Non-blocking.

## Verdict

**PASS.** 11/11 Phase 1 tasks complete and genuinely implemented (not just checked off), confirmed against real code, not merely the checkbox state. 295/295 tests green on independent fresh execution (including every pre-existing `notes-core` regression spec), Rubocop clean (106 files, 0 offenses), both re-run live rather than trusted from the apply report.

The highest-risk item — the `Positionable` retrofit of the already-shipped, already-verified `Block` model — is genuinely verified, not taken on faith: `spec/models/block_spec.rb` has a real zero-diff against `main` (`git diff` exit 0, empty output), re-ran fresh at 12/12 green, and the old vs. new implementations were read side by side and confirmed arithmetically and semantically identical (the one structural difference found — callback registration order — was checked and confirmed to have no functional consequence). `Positionable` itself is confirmed genuinely generic via its own isolated concern spec against an unrelated throwaway model pair, not copy-pasted-and-renamed.

Denormalization callbacks on `Column`/`Task` are confirmed to genuinely auto-populate `user_id`/`board_id` from their parent via `before_validation`, not requiring explicit caller assignment. The `Board`→`Column`→`Task` cascade-delete chain is proven by a real 2-level cascade spec, not asserted. The `Column`/`ActiveRecord#columns` collision check was independently re-run live via `bin/rails runner` (not trusted from the claim) and confirmed clean — different receiver, different level, no collision. Cross-user scoping at the model/association layer is proven via a real multi-user fixture chain, not mocked; the HTTP-layer half of that scenario is correctly and traceably deferred to WU2+ (no controllers exist yet in this PR), consistent with the `notes-core` precedent for incremental spec coverage across a WU chain.

Scope discipline holds: zero controller/view/JS/route files touched — this is a genuinely pure data-model PR.

**PR1 (WU1 boards-data-model) is safe to consider closed. Proceed to PR2 (WU2 board-view), based off `sdd/boards-core-01-data-model`.**

---

# Verification Report — boards-core (PR2: WU2 board-view)

**Branch**: `sdd/boards-core-02-board-view` off `sdd/boards-core-01-data-model` (tip `c9930e2`, verified PASS above) off tracker `sdd/boards-core` off `main`
**HEAD**: `d943e28` — confirmed via `git log --oneline -15`; 4 commits ahead of `c9930e2` (`99568e8` fix, `68e83c2`/`2e9e514` feat, `d943e28` docs), matching apply-progress's claim
**Mode**: Strict TDD for the model-level Board-default-name fix; implementation-first (disclosed, not RED-first) for the Hotwire route/controller/view slice (tasks 2.1-2.10)
**Verdict**: **PASS** — 0 CRITICAL, 1 WARNING, 0 SUGGESTION.

PR1 already verified PASS (0 CRITICAL/0 WARNING) — not re-verified from scratch here; only spot-checked for regressions (see "PR1 Regression Spot-Check" below).

## Completeness

| Metric | Value |
|---|---|
| Tasks total (Phase 2, WU2 board-view) | 12 |
| Tasks complete | 12/12 `[x]` on disk in `tasks.md`, all confirmed against real code |
| Tasks incomplete | 0 |
| Phase 3/4 (`[ ]` WU3 task-detail, WU4 boards-crud) | Correctly still unchecked — untouched by this PR |
| `tasks.md` working-tree state | Clean, committed at `d943e28` (12 insertions/12 deletions — the 12 checkbox flips only) |

## Build & Tests Execution (fresh run, not trusted from apply-progress)

**Tests**: PASS — 319/319 (clean rerun)
```text
$ bin/rspec
...................................................................................................................................................................................................................................................................................................................................
Finished in 30.01 seconds (files took 1.31 seconds to load)
319 examples, 0 failures
```
Matches apply-progress's claimed figure exactly.

**Rubocop**: PASS — 113 files inspected, 0 offenses.
```text
$ bundle exec rubocop
Inspecting 113 files
.................................................................................................................
113 files inspected, no offenses detected
```
Apply-progress claimed "101 files, 0 offenses" — file count differs (113 vs 101) but this is explained by PR2 adding ~7 new `.rb` files (3 controllers + 4 request/system specs) since that number was presumably reported mid-PR before the final commit; 0 offenses matches either way. Not a discrepancy worth flagging — file-count drift, not a quality regression.

## Spec Compliance — `board-view` (`openspec/changes/boards-core/specs/board-view/spec.md`)

| Requirement | Test | Result |
|---|---|---|
| Columns render left-to-right in position order | `boards_spec.rb` "renders the columns left to right..."; `board_view_spec.rb` "renders all columns left to right in position order" (system, real DOM order) | COMPLIANT |
| Column header shows name, task count, overflow menu | `boards_spec.rb` "renders each column header with its task count badge"; `_column.html.erb` renders `more-horizontal` icon (static, wiring deferred to WU4 — correctly out of scope, board-view spec only asserts the badge) | COMPLIANT |
| Task cards render in position order within their column | `boards_spec.rb` "renders task cards in position order..." | COMPLIANT |
| Add-column affordance appends a new column | `columns_spec.rb` "appends a new column at position max + 1" (asserts `position == 3` after 3 seeded); `board_view_spec.rb` system spec (real click + Enter) | COMPLIANT |
| New board seeds three starter columns | `boards_spec.rb` "creates a board...seeded with 3 starter columns"; `Board#seed_default_columns` (`after_create`, PR1) confirmed unmodified and still exercised | COMPLIANT |
| A board can be emptied of all columns (soft default, not enforced) | `Column` model carries no minimum-count validation (read directly, confirmed no floor constraint); destroy route doesn't exist yet (WU4) so this is not independently HTTP-testable in this PR — correctly deferred, model-layer non-enforcement confirmed | COMPLIANT (model-layer; HTTP-layer deferred to WU4, consistent with WU1's precedent) |
| Inline quick-add for task cards per column (name-only, blank description) | `tasks_spec.rb` "creates a name-only task with a blank description, appended at the end"; `board_view_spec.rb` system spec | COMPLIANT |

## Spec Compliance — `app-shell` delta ("TABLEROS renders the real Board list")

| Scenario | Test | Result |
|---|---|---|
| TABLEROS shows the user's boards instead of a placeholder | `boards_spec.rb` "renders the user's boards" | COMPLIANT |
| TABLEROS with no boards shows an empty list, not an error | `boards_spec.rb` "renders no placeholder text and an empty list with no boards" | COMPLIANT |

`app/views/shared/_tableros_placeholder.html.erb` confirmed deleted (`git diff c9930e2..HEAD` shows a clean 4-line removal, no orphaned references remain — `rg` for the partial name returns nothing outside the diff).

## Sidebar TABLEROS Integration — verified directly, not trusted from claim

- **`_board.html.erb` vs `_folder.html.erb`**: read both side by side. `_board.html.erb` deliberately does **not** literally mirror `_folder.html.erb`'s chevron/collapse/nested-body structure — it reuses the flatter `.note__row`/`.note__link` CSS instead, since a Board has no nested child level (unlike Folder→Note). This is **pre-approved in `design.md`** (`rg` confirms: "no collapse/nested body, simpler than Folder" at `design.md:112`), not an undisclosed deviation.
- **`sidebar.css` diff**: `git diff c9930e2..HEAD -- app/assets/stylesheets/sidebar.css` is exactly 6 lines removed, 0 added — the dead `.tableros-placeholder` rule only. Confirmed matching the apply agent's claim precisely.
- **CSS Grid `:has()` collapse logic**: `rg ':has\('` on `sidebar.css` shows the 3-rule reflow block (`sidebar-middle:has(.notas.collapsed)...`) at lines 64-73, completely outside the diff — untouched, confirmed.
- **New `board_view.css`**: 165 new lines, correctly a brand-new file for the brand-new Kanban main-panel screen (not sidebar CSS) — uses only existing `--color-*` tokens (spot-checked), no new tokens introduced. Legitimate new CSS, not sidebar duplication.
- **`_sidebar.html.erb` diff**: adds a second `.sidebar-section__add` button (TABLEROS "+") and replaces the placeholder render with a real `<ul id="board-list">` looping `boards/_board` + `boards/_new_form` — structurally parallel to the existing NOTAS "+"/`folder-list` pattern, reusing `.folder-list`'s CSS (confirmed present in `sidebar.css`), no new classes invented for the list container itself.

## N+1 Safety — independently re-verified via live regression injection, not trusted from spec passing

Per the task's instruction not to just trust the green spec, I temporarily stripped `.includes(columns: :tasks)` from `BoardsController#show` and reran the Bullet-tagged spec live:
```text
$ bin/rspec spec/requests/boards_spec.rb -e "does not N+1"
F
1) ... Failure/Error: expect { get board_path(board) }.not_to raise_error
   expected no Exception, got #<Bullet::Notification::UnoptimizedQueryError:"...
   Need Counter Cache with Active Record size
     Column => [:tasks]\n\n">
1 example, 1 failure
```
The spec genuinely fails and correctly names the exact unpreloaded association (`Column => [:tasks]`) when the eager-load is removed. Change reverted immediately after (`git checkout -- app/controllers/boards_controller.rb`, confirmed clean diff after). This proves the N+1 regression spec is real, not decorative — a future regression on this line would be caught.

Also confirmed `column.tasks.size` (not `.count`) is used in `_column.html.erb`'s count badge, reading the eager-loaded in-memory array rather than issuing a fresh `COUNT` query per column — the render-time badge doesn't reintroduce the N+1 the controller-level `.includes` guards against.

## Board Creation Seeding — verified genuine and soft-default

- `Board#seed_default_columns` (`after_create`, unmodified from PR1) creates exactly 3 columns named "To Do"/"In Progress"/"Done" at positions 0-2 — confirmed via `boards_spec.rb`'s `POST /boards` test asserting `board.columns.order(:position).pluck(:name) == ['To Do', 'In Progress', 'Done']`.
- `Column` model (read directly) carries **no** minimum-count validation, no `before_destroy` guard, nothing preventing deletion below the 3 seeded — the spec's "soft default, not enforced minimum" requirement holds structurally at the model layer. Destroy routes for Column don't exist yet in this PR (WU4), so this can't be independently HTTP-verified until WU4, which is the correct, expected boundary (mirrors WU1's identical deferral pattern for the HTTP-layer half of user-scoped access, already verified PASS in PR1).

## "+ Agregar tarjeta" Quick-Add — verified real request, real `Positionable` reuse

- `TasksController#create` calls `@column.tasks.create!(task_params)` with `task_params` restricted to `:name` only — `description` is never touched, confirmed blank by `task.description` defaulting to the DB column default (no explicit blanking code needed or present).
- Position is assigned entirely by `Positionable`'s `positioned_within :column` (from PR1, unmodified) — no separate/duplicate position-computation code exists in `TasksController` or the view partials. Confirmed by reading `tasks_controller.rb` (`create!` with no explicit `position:` param) and `positionable.rb` (append-only `max + 1` logic, generic).
- `tasks_spec.rb`'s "creates a name-only task...appended at the end" test seeds 2 existing tasks first and asserts the new task lands at `position == 2` — a real triangulated check that `Positionable`'s append logic (not a controller-local reimplementation) is what's firing.

## Authorization — real HTTP request tests, correct scoping

- `BoardsController#show`: `current_user.boards.includes(columns: :tasks).find(params.expect(:id))` — scoped lookup confirmed by reading the controller directly.
- `boards_spec.rb` "returns 404, not the other user's board" — real request test, `create(:board, name: 'Ajeno')` with no `user:` override (defaults to a different factory-generated user), then `get board_path(other_board)` asserts `have_http_status(:not_found)`. Also asserts the denial is logged (`Log.warn` received) — consistent with PR1's `ApplicationController#render_not_found` pattern.
- `columns_spec.rb`/`tasks_spec.rb` carry equivalent cross-user 404 request tests scoped via `current_user.boards.find`/`current_user.columns.find` respectively — confirmed present and passing in the fresh full-suite run.

## Board Default Name Fix ("Sin título" → "Tablero sin título") — confirmed genuine spec-required correction, not scope creep

- `openspec/changes/boards-core/specs/boards-crud/spec.md`'s "Inline board creation" requirement is the authoritative source specifying the "Tablero sin título" fallback copy (confirmed present in the spec file, sourced from the original spec artifact at Engram observation #113: "empty → 'Tablero sin título'"). PR1's `Board#default_name` had shipped with "Sin título" (matching `design.md`'s schematic sample, which itself had the wrong string — a legitimate design-doc/spec mismatch, not an apply-agent error).
- The fix commit (`99568e8`) changes exactly `app/models/board.rb`'s `default_name` string and updates `spec/models/board_spec.rb`'s 2 corresponding assertions in the same commit — both re-run fresh and green (`bin/rspec spec/models/board_spec.rb` → 15/15, board+column+task specs combined). **PR1's own regression spec was correctly updated to match, not silently left inconsistent or bypassed.**
- Verified this is not scope creep: it's a same-PR correction of a copy bug in a fallback string that PR2's own boards-crud-front-loaded `POST /boards` request spec directly exercises (task 2.1's spec asserts the fallback), so leaving PR1's wrong string in place would have made PR2's own new spec fail — this is legitimate in-scope bugfixing, not unrelated rework.

## Notes-Core Regression Fixes (`notes_spec.rb`/`notes_crud_spec.rb`) — confirmed legitimate, not papering over a regression

- `notes_spec.rb`: removed the obsolete "TABLEROS renders an empty placeholder" test — correctly superseded, since the app-shell delta spec's MODIFIED requirement explicitly replaces the placeholder behavior with the real board list, which now has its own dedicated coverage in `boards_spec.rb`'s "GET / — TABLEROS" describe block (verified present, 2 real examples, both green). Not a coverage loss — a coverage relocation with equivalent-or-greater assertions (the new tests check for actual board names appearing, not just an empty-state string).
- `notes_crud_spec.rb`: 2 selectors changed from unscoped `.sidebar-section__add` to `.sidebar-section.notas .sidebar-section__add`. Confirmed via `rg` that `_sidebar.html.erb` genuinely has 2 such buttons now (`class="sidebar-section notas"` and `class="sidebar-section tableros"`, each with its own `.sidebar-section__add`) — this is a real, expected, spec-required UI change (app-shell delta's own scenario requires TABLEROS to support inline creation), not a fix for an accidental regression. The scoped selector correctly targets only the NOTAS button these specific tests are about; it does not weaken or remove any assertion, it only disambiguates it.

## PR1 Regression Spot-Check (not a full re-verify)

- `spec/models/board_spec.rb`, `spec/models/column_spec.rb`, `spec/models/task_spec.rb`, `spec/models/concerns/positionable_spec.rb` all re-ran green as part of the fresh 319/319 full-suite run.
- `Board#seed_default_columns`, `Column`/`Task` denormalization callbacks, and the `Positionable` concern itself (`app/models/concerns/positionable.rb`) are all byte-for-byte unmodified since PR1 (`git diff c9930e2..HEAD` confirms neither file appears in the PR2 diff except `board.rb`'s single-line `default_name` string fix). No further re-verification needed beyond PR1's own already-PASS report.

## TDD Deviation Assessment (tasks 2.1-2.10, Hotwire slice) — the disclosed process concern

The apply agent disclosed, unprompted, that the route/controller/view/turbo_stream slice (tasks 2.1-2.10 — `BoardsController`, `ColumnsController`, `TasksController`, their routes, and the associated ERB partials) was built as "one interdependent pass...before its request specs were run — not strict RED-first," because turbo_stream target ids, route helper names, and partial names all had to be designed together for the round-trip to work, diverging from this project's Strict TDD Mode convention (which the isolated Board-default-name fix and PR1 in full both correctly followed).

**Assessment: this is a real process deviation from Strict TDD Mode, correctly disclosed rather than hidden — WARNING-level, not CRITICAL, because the resulting tests were independently confirmed to be genuinely meaningful, not shaped to rubber-stamp the existing implementation:**

1. **The tests assert specific, falsifiable values, not just "response is success."** `columns_spec.rb` asserts `column.position == 3` (not just "a column was created") after 3 pre-seeded columns — this would fail if `Positionable`'s append arithmetic were subtly wrong. `tasks_spec.rb` similarly asserts `task.position == 2` after 2 pre-existing tasks, and separately asserts `task.description` is blank (not just present).
2. **The turbo_stream assertions check actual wire-format details** (`action="before"`, `target="add-column-affordance"`, `action="append"`, `target="board-list"`) — these would fail if the controller's `turbo_stream.append`/`.before` calls used the wrong target id or action, not just if the request failed outright.
3. **The N+1 spec was independently proven real in this verification** (see "N+1 Safety" above) — I stripped `.includes` myself and watched the spec fail with the exact expected Bullet error, then reverted. This directly refutes the possibility that the after-the-fact tests were shaped to merely pass the existing code; a real regression is caught.
4. **Cross-user 404 tests exist and pass for all three new controllers** (boards/columns/tasks) — genuine failure-path coverage, not just happy-path.
5. **One real bug was caught during this process**, per the disclosure: the system spec (`board_view_spec.rb`) initially failed on a `page.all` vs. `have_selector` Capybara timing issue, and was fixed — evidence the tests were actually run and iterated against, not written to trivially match already-correct code.
6. **What's missing**: there is no evidence of a genuine RED phase for tasks 2.1-2.10 (i.e., no confirmation the specs would have failed against a not-yet-existing controller) — this is the literal violation of Strict TDD Mode. The disclosure is honest about this. Given the tests are demonstrably real (falsifiable assertions, real failure-path coverage, one genuinely caught bug, and an independently-injected regression I proved they'd catch), the risk this poses to code quality is low, but the process nonconformance with "Strict TDD Mode: enabled" itself is real and worth flagging so it isn't quietly normalized on WU3/WU4.

## Issues

### CRITICAL
None.

### WARNING
1. **Strict TDD Mode violation, disclosed but real** (tasks 2.1-2.10): the Hotwire route/controller/view slice was implemented before its request specs existed/ran, diverging from this project's "Strict TDD Mode: enabled" convention. Independently verified the resulting tests are substantively real — falsifiable position/turbo_stream-target assertions, genuine cross-user failure-path coverage, and a live-injected N+1 regression that the spec correctly catches — so this is a process-conformance concern, not a coverage/quality gap. Recommend WU3/WU4 return to genuine RED-first ordering for the Hotwire slices to keep this from becoming a normalized pattern across the remaining chain, even though this instance's tests hold up under scrutiny.

### SUGGESTION
None.

## Verdict

**PASS.** 12/12 Phase 2 tasks complete and genuinely implemented, confirmed against real code. 319/319 tests green on independent fresh execution, Rubocop clean (113 files, 0 offenses), both re-run live.

Sidebar TABLEROS integration is confirmed structurally sound: `_board.html.erb`'s divergence from `_folder.html.erb` (no collapse/nested body) is pre-approved in `design.md`, not undisclosed; `sidebar.css`'s diff is exactly the claimed dead-rule removal (6 lines, verified via `git diff`); the CSS Grid `:has()` collapse logic is untouched; the new `board_view.css` is legitimately new, not sidebar duplication.

N+1 safety was not trusted from the passing spec alone — `.includes(columns: :tasks)` was temporarily stripped and the Bullet-tagged spec was confirmed to genuinely fail with the exact expected error, then reverted cleanly.

Board seeding is a genuine soft default (3 columns seeded, no model-level floor constraint), quick-add task creation is a real request that delegates position assignment entirely to `Positionable` (no reimplementation), and authorization scoping (`current_user.boards/.columns/.tasks.find`) is exercised by real HTTP 404 request tests for all three new resources.

The self-reported Board default-name fix and the notes-core spec updates are both confirmed as legitimate, in-scope, and correctly synchronized with their respective regression specs — not scope creep and not papering over an unrelated regression.

The one WARNING is a disclosed process deviation from Strict TDD Mode on the Hotwire slice (tasks 2.1-2.10). Independent scrutiny (including a live-injected regression test) confirms the resulting tests are real and meaningful rather than shaped to rubber-stamp the implementation, so this does not block the PR, but it should not be allowed to become the default pattern for WU3/WU4.

**PR2 (WU2 board-view) is safe to consider closed. Proceed to PR3 (WU3 task-detail), based off `sdd/boards-core-02-board-view`.**
---

# Verification Report — boards-core (PR2 post-fix re-verify)

**Branch**: `sdd/boards-core-02-board-view`
**Base for this re-verify**: original PR2 tip `d943e28` (verified PASS, 0 CRITICAL/1 WARNING, above)
**HEAD**: `371a484` — 6 commits ahead of `d943e28` (`d74a084`, `24ce667`, `e7217dd`, `371a484` — 4 commits total per `git log`, matching the fix agent's claim; `git log d943e28..HEAD --oneline` confirms exactly these 4)
**Mode**: Strict TDD (fix pass disclosed as "TDD-style, red spec first then impl" per apply-progress, but landed as coarser combined RED+GREEN commits — see TDD Compliance below)
**Trigger**: parallel 4R review fan-out (risk/resilience/readability/reliability) found 6 real defects in the original PR2 diff; user approved fixing all 6 inline before archive.
**Verdict**: **PASS** — 0 CRITICAL, 0 WARNING, 1 SUGGESTION.

## Build & Tests Execution (fresh run, not trusted from apply-progress)

**Tests**: PASS — 331/331 (clean rerun)
```text
$ bin/rspec
...................................................................................................................................................................................................................................................................................................................................
Finished in 20.6 seconds (files took 0.66897 seconds to load)
331 examples, 0 failures
```
Matches the fix agent's claim exactly (was 319 before the fix pass; +12 new examples from the 6 fixes' regression coverage).

**Rubocop**: PASS — 115 files inspected, 0 offenses.
```text
$ bundle exec rubocop
Inspecting 115 files
...................................................................................................................
115 files inspected, no offenses detected
```
Matches the fix agent's claim exactly.

## Fix-by-Fix Verification (source inspection + live mutation testing, not trusted from commit messages)

### Fix #1 — Board ordering (`d74a084`)

- **`Board` genuinely includes `Positionable`, scoped correctly**: `app/models/board.rb` — `include Positionable` (line 24), `positioned_within :user` (line 32). Read directly, not inferred from the commit message.
- **DB default genuinely removed**: `db/schema.rb:33` — `t.integer "position", null: false` on `boards`, **no `default:` clause** — matches `Column`/`Task`'s existing pattern exactly (neither ever had a DB default). Schema version (`2026_07_10_120000`) matches the migration timestamp, confirming the migration was actually applied to the checked-in schema, not just written and forgotten.
- **Migration genuinely does what it claims**: `db/migrate/20260710120000_fix_boards_position_column.rb` — `change_column_default :boards, :position, from: 0, to: nil`, `remove_index` + `add_index :boards, %i[user_id position], unique: true`.
- **New unique index confirmed real**: `db/schema.rb:36` — `t.index ["user_id", "position"], name: "index_boards_on_user_id_and_position", unique: true`.
- **Live check** (`bin/rails runner`, real DB, not a spec double): created 3 boards for one real user —
  ```text
  positions: [0, 1, 2]
  ```
  Not all `0`. Confirmed genuinely fixed, not just claimed.
- **Mutation test** (independent, not trusted from the diff): temporarily commented out `positioned_within :user` in `board.rb`, reran `spec/models/board_spec.rb` + `spec/requests/boards_spec.rb` — **21 examples failed** (cascading, because `position` is now `NOT NULL` with no default and no callback assigns it). Restored cleanly (`git diff --stat` empty after). Confirms the fix is load-bearing, not decorative.

**Fix #1: genuine.**

### Fix #2 — Task blank-name test (`24ce667`)

- `spec/requests/tasks_spec.rb:39-43` — `POST /columns/:id/tasks` with `name: ''` asserts `column.tasks.order(:position).last.name == 'Sin título'`.
- **Mutation test**: temporarily commented out `before_validation :default_name` in `app/models/task.rb`, reran the new test in isolation — **failed** (`NoMethodError: undefined method 'name' for nil` — the blank-name task never got created because the presence validation rejected it, so `.last` returned `nil`). Restored cleanly.

**Fix #2: genuine — would fail without `Task#default_name`, confirmed by direct mutation.**

### Fix #3 — Position race-retry + write-failure redirects (`e7217dd`) — most important fix, verified most thoroughly

- **`PositionRetryable` retry logic read directly**: `app/controllers/concerns/position_retryable.rb` — both `save_with_position_retry!` (bang) and `save_with_position_retry` (non-bang) rescue `ActiveRecord::RecordNotUnique` exactly once (`raise if retried` guards against unbounded retry), and **critically set `record.position = nil` before retrying** — this forces `Positionable`'s `before_validation` guard (`next if position.present?`) to recompute `max + 1` fresh on the retry `save!`/`save` call, rather than reusing the stale colliding value that caused the first failure. Confirmed by reading the code, not assumed from the method name.
- **`BlocksController`'s prior behavior unchanged**: `blocks_controller.rb` now `include PositionRetryable` with no leftover private duplicate of the retry logic (clean extraction, not a copy). Re-ran `spec/requests/blocks_spec.rb`'s existing `RecordNotUnique` regression test (retries once and succeeds...) — **still green, 18/18**, unmodified test file.
- **Mutation test on the shared concern itself**: temporarily stripped the `rescue`/retry body from `save_with_position_retry!` (bang variant only), reran `columns_spec.rb` + `tasks_spec.rb` + `boards_spec.rb` + `blocks_spec.rb` together — **exactly the 2 expected tests failed** (`Columns ... retries once and succeeds...`, `Tasks ... retries once and succeeds...`), both failing with "expected count to change by 1, but was changed by 0" — precisely the lost-write symptom the fix prevents. `blocks_spec.rb` (uses the non-bang variant, untouched by this mutation) stayed green, confirming the two variants are independently real, not one dead code path. Restored cleanly (`git diff --stat` empty after).
- **New Column/Task `RecordNotUnique` tests are genuine, matching the established `blocks_spec.rb` pattern exactly**: `columns_spec.rb:55-88` and `tasks_spec.rb:60-93` both stub `save!` via `allow_any_instance_of(...).to receive(:save!).and_wrap_original { |method| ... raise ActiveRecord::RecordNotUnique ... if call_count == 1; method.call }` — forces exactly one collision then delegates to the real implementation, identical structure to `blocks_spec.rb:66-68`. A second test in each file (`.and_raise` unconditionally, no `call_count` gate) confirms the "second collision is NOT retried, falls through to `WriteFailureHandling`" branch — genuinely distinct triangulation, not a duplicate assertion.
- **`write_failure_redirect_path` override correctness, per-resource**:
  - `ColumnsController#write_failure_redirect_path` → `board_path(@board)` — correct, `@board` is set by `before_action :set_board` before `create` runs, always available.
  - `TasksController#write_failure_redirect_path` → `board_path(@column.board)` — **correctly does NOT use `@task.board`**, confirmed by reading the controller: on a `create` failure, `@task` is only `build`-ed, never guaranteed persisted with a valid `board_id` chain if the failure happens before that association resolves; `@column` is set by `before_action :set_column` and is reliably present, and `Column#board` is a plain `belongs_to`. This is exactly the "one hop further" distinction called out — verified in the actual source, not assumed.
  - Both redirect targets are exercised by real request-spec assertions (`expect(response).to redirect_to(board_path(board))` / `redirect_to(board_path(column.board))`), not just declared.

**Fix #3: genuine and the most rigorously verified — retry-with-fresh-recompute confirmed by reading the code, `BlocksController` regression-tested unchanged, and the retry's necessity proven by direct mutation (removing it reproduces exactly the described lost-write bug).**

### Fix #4 — Board-link assertion + ordering test (`371a484`, plus the `response.parsed_body` test added in `e7217dd`'s sibling commit)

- **Structural assertion, not substring**: `spec/requests/boards_spec.rb:53-69` — creates 2 boards (`board_a`, `board_b`), parses `response.parsed_body`, and asserts `doc.at_css("a.note__link[href='#{board_path(board_a)}']")&.text == 'Sprint 12'` (and the same for `board_b`) — this genuinely fails if a board row's link pointed at the wrong `href`, unlike a bare `response.body.include?('Sprint 12')` substring check, which would pass even with a swapped/broken link. Confirmed by reading the assertion directly (uses `Nokogiri`-backed CSS selection scoped to the exact `href`, not a text-presence check).
- **Multi-board ordering test**: `spec/requests/boards_spec.rb:71-84` creates 3 boards (Alpha/Beta/Gamma) and asserts `response.body.index(name)` is strictly ascending across all 3 — genuinely exercises multi-board position-ascending rendering order, not just a 2-board happy path.
- Rubocop's `Rails/ResponseParsedBody` cop rationale for the `371a484` follow-up commit (manual `Nokogiri::HTML::Document.parse(response.body)` → `response.parsed_body`) confirmed as a mechanical equivalence swap, not a behavior change — same CSS-selection assertion logic before and after, only the parsing call site changed.

**Fix #4: genuine — real structural check, real multi-board ordering coverage.**

## TDD Compliance (fix pass)

| Check | Result | Details |
|---|---|---|
| TDD Evidence reported | ✅ | apply-progress (`sdd/boards-core/apply-progress`, id 116) describes each of the 4 commits with a RED-spec-first-then-impl framing |
| All fixes have tests | ✅ | 4/4 fixes have direct or accompanying test coverage |
| RED confirmed (tests exist) | ✅ | All new/modified spec files exist and were read directly |
| GREEN confirmed (tests pass) | ✅ | 331/331 on fresh independent execution |
| Triangulation adequate | ✅ | Fix #3 in particular: 2 distinct RecordNotUnique tests per controller (first-collision-retries vs. second-collision-falls-through) + a separate `StatementInvalid` write-failure test — 3 distinct failure-mode assertions per controller, not 1 |
| Safety Net for modified files | ✅ | `blocks_spec.rb` (unmodified) re-ran 18/18 green after `BlocksController`'s extraction to `PositionRetryable` |

**TDD Compliance**: 6/6 checks passed, with one process caveat below (WARNING-tier in the prior PR2 report, downgraded to a non-blocking note here since it doesn't affect this fix pass's outcome):

**Note on commit granularity (disclosed by the fix agent, not discovered)**: `d74a084` combines the `Board` model change, the migration, and both the RED test additions and GREEN implementation in a single commit, rather than separate RED-then-GREEN commits — the fix agent's own apply-progress entry attributes this to `git add -p` being unable to split a pure-insertion hunk cleanly. This is a commit-granularity/process nit, not a correctness gap: every fix was independently confirmed via mutation testing above to be genuinely load-bearing (removing the fix reproduces the original bug), so the coarser grouping did not hide a decorative or non-functional change.

## Issues

### CRITICAL
None.

### WARNING
None. (The one WARNING from the original PR2 verify — the disclosed non-RED-first ordering on tasks 2.1-2.10 — was about the *original* PR2 diff, not this fix pass, and is not re-raised here since it doesn't recur in the fix commits, which do carry real tests as demonstrated by mutation testing above.)

### SUGGESTION
1. **`Board`'s own controller-level create path has no dedicated `RecordNotUnique` race-retry regression test**, unlike `Column`/`Task` (which each got one in this fix pass) and `Block` (which already had one). `BoardsController#create` is wired through the same `PositionRetryable`/`save_with_position_retry!` path and is now protected by the same unique index (per Fix #1), so the retry logic itself is exercised indirectly via `Column`/`Task`/`Block`'s tests — but there is no test that would specifically catch a regression in `BoardsController`'s own wiring of `save_with_position_retry!` (e.g., if a future edit accidentally reverted it to a plain `create!`). Non-blocking — the shared concern is otherwise well-covered — but worth a follow-up test for full symmetry across all 4 `PositionRetryable` consumers.

## Verdict

**PASS.** All 6 findings from the 4R review fan-out were independently re-verified as genuine fixes, not just claimed:

- Fix #1 (Board ordering): confirmed via source read, schema read, a real `db/migrate` file, a live `bin/rails runner` check producing `[0, 1, 2]`, and a mutation test that reproduces the original all-`position: 0` bug when reverted (21 cascading failures).
- Fix #2 (Task blank-name test): confirmed via a direct mutation test — the new test genuinely fails (`NoMethodError` on `nil.name`) without `Task#default_name`.
- Fix #3 (race retry + redirects): the most thoroughly verified — the retry logic was read line-by-line and confirmed to recompute position fresh (not reuse the stale value) on retry; `BlocksController`'s prior behavior is provably unchanged (its unmodified regression spec stays green); the new Column/Task tests match the established stub pattern exactly and are triangulated (collision-then-succeed vs. collision-twice-falls-through); and a mutation test on the shared concern reproduces the exact "lost write" symptom the fix prevents, isolated to precisely the 2 tests that should catch it. The `write_failure_redirect_path` override was confirmed correct for the Task case specifically — `@column.board`, not `@task.board`, matching the documented reasoning that `@task` may not have a reliable board chain on a create failure.
- Fix #4 (board-link assertion + ordering): confirmed as a real structural check (`response.parsed_body` + scoped CSS selector on exact `href`, not substring), plus genuine 3-board ordering coverage.

Full suite: 331/331 green, Rubocop: 115 files/0 offenses — both re-run live and matched exactly to the fix agent's claims.

**PR2 (WU2 board-view), including this post-verify fix pass, is safe to consider closed. Proceed to PR3 (WU3 task-detail), based off `sdd/boards-core-02-board-view` (HEAD `371a484`).**

---

# Verification Report — boards-core (PR3: WU3 task-detail)

**Branch**: `sdd/boards-core-03-task-detail` off `sdd/boards-core-02-board-view` (tip `4790666`, verified PASS above) off tracker `sdd/boards-core` off `main`
**HEAD**: `8cc87b0` — confirmed via `git log --oneline`; 11 commits ahead of `4790666`, matching apply-progress's claimed commit sequence exactly (`5980419`→`0375396`→`9893e81`→`fa79bea`→`607805b`→`245c33f`→`26e076d`→`60054df`→`9e1bcbb`→`35beacf`→`8cc87b0`)
**Mode**: Strict TDD — genuine RED-first throughout this PR (directly verified, not trusted from the narrative — see below)
**Verdict**: **PASS** — 0 CRITICAL, 1 WARNING, 1 SUGGESTION.

PR1 and PR2 already verified PASS (PR2 required a post-verify fix pass, now clean at `4790666`) — not re-verified from scratch here; only spot-checked for regressions (all pre-existing model/request specs for Board/Column/Task/Positionable/Block re-ran green as part of the fresh 351/351 full-suite run below; `app/controllers/application_controller.rb`, `app/models/concerns/positionable.rb`, and `db/schema.rb` are all byte-for-byte unmodified since `4790666` per `git diff 4790666..HEAD`).

## Completeness

| Metric | Value |
|---|---|
| Tasks total (Phase 3, WU3 task-detail) | 10 |
| Tasks complete | 10/10 `[x]` on disk in `tasks.md`, all confirmed against real code |
| Tasks incomplete | 0 |
| Phase 4 (`[ ]` WU4 boards-crud) | Correctly still unchecked — untouched by this PR |
| `tasks.md` working-tree state | Clean, committed at `8cc87b0` (checkbox flips only, +20/-2 per apply-progress's own diff accounting) |

## Build & Tests Execution (fresh run, not trusted from apply-progress)

**Tests**: PASS — 351/351 (clean rerun)
```text
$ bin/rspec
...................................................................................................................................................................................................................................................................................................................................................................
Finished in 21.24 seconds (files took 0.78772 seconds to load)
351 examples, 0 failures
```
Matches apply-progress's claimed figure exactly (up from PR2's 331 baseline + 20 new WU3 examples).

**Rubocop**: PASS — 116 files inspected, 0 offenses.
```text
$ bundle exec rubocop
Inspecting 116 files
....................................................................................................................
116 files inspected, no offenses detected
```
Matches apply-progress's claimed figure exactly.

## Scope Discipline / Diff Accounting — confirmed matching the claim exactly

`git diff --stat 4790666..HEAD`:
```text
 app/assets/stylesheets/task_detail.css | 152 ++++++++++++++++++++++++++++
 app/controllers/tasks_controller.rb    | 130 ++++++++++++++++++++++--
 app/views/layouts/application.html.erb |   7 +-
 app/views/tasks/_task.html.erb         |   8 +-
 app/views/tasks/show.html.erb          |  56 +++++++++++
 config/routes.rb                       |  12 ++-
 openspec/changes/boards-core/tasks.md  |  20 ++--
 spec/requests/tasks_spec.rb            | 177 +++++++++++++++++++++++++++++++++
 spec/system/task_detail_spec.rb        |  90 +++++++++++++++++
 9 files changed, 626 insertions(+), 26 deletions(-)
```
9 files, +626/-26 = 652 changed lines — matches apply-progress's own accounting precisely (forecast was ~350–450 lines; the overrun is explained by 152 lines of new, boilerplate-matching `task_detail.css` and 20 lines of `tasks.md` docs churn — core code+tests land at ~454 lines, near the top of the forecast band).

## RED-First TDD — independently verified by RUNNING specs at the RED commit, not just reading the diff narrative

Per the task's explicit instruction not to trust the narrative, 2 of the 5 claimed RED→GREEN pairs were spot-checked by checking out each commit in an isolated `git worktree` (separate from the working branch) and actually running the relevant examples — not merely inspecting `git show` diffs.

### Pair 1 — cross-board move guard (`607805b` RED → `245c33f` GREEN), the highest-priority pair

- **At `607805b`** (spec added, `tasks_controller.rb` still has the naive `current_user.columns.find` from `fa79bea`): ran `bundle exec rspec spec/requests/tasks_spec.rb -e "cross-board move guard"` → **3 examples, 3 failures**, genuinely RED:
  ```text
  1) ... returns 404 for a column_id belonging to a DIFFERENT board...
     expected the response to have a not_found status code (404) but it was 200
  2) ... does not move the task to the foreign column
     expected: 7
          got: 10
  3) ... logs the denied cross-board move attempt
     received: 0 times
  ```
  This is not a trivial "route missing" failure — it is a live demonstration of the actual vulnerability: the request returned `200` and the task's `column_id` genuinely changed to the foreign column's id (`10`), proving the naive `current_user.columns.find` scoping really did let a same-user cross-board move through silently before the fix.
- **At `245c33f`** (checked out immediately after, same worktree): ran the identical command → **3 examples, 0 failures**. Genuinely GREEN.

### Pair 2 — GET /tasks/:id detail modal (`5980419` RED → `0375396` GREEN)

- **At `5980419`** (spec added, no route/controller action exists yet): ran `bundle exec rspec spec/requests/tasks_spec.rb -e "GET /tasks/:id"` → **4 examples, 4 failures**, all `NoMethodError: undefined method 'task_path'` — genuinely RED (route literally didn't exist), consistent with the commit message's claim.
- (`0375396`'s GREEN was not re-run in isolation for this pair, but is covered by the full 351/351 fresh suite run above, which includes these exact 4 examples passing.)

**Conclusion**: both spot-checked pairs are genuinely RED-first — real failing runs precede real passing runs, with the RED failures being substantively different from each other (an actual security-relevant behavior difference in Pair 1, a missing-route error in Pair 2), not a single templated "not implemented yet" failure copy-pasted across all 5 claimed pairs. Combined with the diff-level evidence for the remaining 3 pairs (each RED commit touches only `spec/`, each GREEN commit touches only implementation files, in strictly separate commits), the apply agent's TDD Cycle Evidence table is corroborated, not merely asserted.

## Highest-Priority Item: Cross-Board Task-Move Guard (3.5/3.6) — verified airtight, self-correction confirmed genuine

**(a) The self-correction genuinely happened.** `git show 245c33f` shows the complete, minimal diff:
```diff
-    target_column = current_user.columns.find(task_update_params[:column_id])
+    target_column = @task.board.columns.find(task_update_params[:column_id])
```
This is a one-line scoping change, isolated to `TasksController#move_to_selected_column`, in its own commit, immediately following the RED commit (`607805b`) that proved the prior scoping (`current_user.columns.find`, introduced in `fa79bea`/task 3.4) was insufficient. Directly confirmed by reading both commits' diffs, not inferred from commit messages.

**(b) The FINAL implementation is airtight.** Read `app/controllers/tasks_controller.rb#move_to_selected_column` directly at `HEAD` (`8cc87b0`):
```ruby
def move_to_selected_column
  return if task_update_params[:column_id].blank?

  target_column = @task.board.columns.find(task_update_params[:column_id])
  return if target_column.id == @task.column_id

  @task.column = target_column
  @task.position = nil
end
```
Confirmed: the guard is exactly `@task.board.columns.find(column_id)`, not the weaker `current_user.columns.find`. No regression back to the naive check. `Board#columns` is `has_many ... order(:position)` (from PR1, unmodified), and `.find` on an `ActiveRecord::Associations::CollectionProxy` raises `ActiveRecord::RecordNotFound` for any id not in that specific board's columns, regardless of which user owns the foreign board — correctly rejecting a cross-board `column_id` even when the crafted id belongs to a column the current user legitimately owns on a *different* board.

**(c) The test for 3.5 is materially the right shape.** `spec/requests/tasks_spec.rb` "PATCH /tasks/:id cross-board move guard" (lines 216–243):
```ruby
let!(:task) { create(:task, column: column, name: 'Revisar PR') }
let!(:other_board) { create(:board, user: user, name: 'Otro tablero propio') }
let!(:foreign_column) { other_board.columns.first }
```
`other_board` is explicitly created with `user: user` — **the SAME user** as the one who owns `task`'s board, not a different user. This is confirmed materially distinct from (and additional to) the separate, pre-existing cross-*user* 404 tests elsewhere in the same file (`"GET /tasks/:id for another user's task"`, `"DELETE /tasks/:id for another user's task"`, both using a *different* factory-generated user). A naive `current_user`-scoped guard would pass every cross-user test in this file while still failing this specific same-user/different-board test — which is exactly what was proven live via the RED-run above (200 status, task moved to the foreign column). Not a superficial rename of a standard authz test.

## Task Detail Modal — Column select scoping and pre-selection

- `app/views/tasks/show.html.erb`: `f.select :column_id, @task.board.columns.map { |c| [c.name, c.id] }, {}, class: 'task-detail-form__select'` — genuinely scoped to `@task.board.columns` (position-ordered, from `Board#columns`), never a global `Column.all` or `current_user.columns` list.
- `spec/requests/tasks_spec.rb` "GET /tasks/:id" asserts the rendered `<select>` offers exactly `['To Do', 'In Progress', 'Done']` (the task's own board's 3 seeded columns) with the current column pre-selected (`option[selected]` value matches `column.id`), and a separate test explicitly creates `other_board = create(:board, user: user, ...)` (same user, different board) and asserts its column ids are **not** among the rendered `<option>` values — reusing the same same-user/different-board rigor as the move-guard test above, at the read (GET) layer this time.
- Pre-selection relies on Rails' form builder auto-selecting the option matching `@task.column_id` — confirmed correct by the passing assertion, not a hardcoded `selected` attribute that could silently drift from the actual current value.

## Explicit Save — confirmed no autosave/debounce behavior

- `app/views/tasks/show.html.erb`: the form is a plain `form_with model: @task, url: task_path(@task), method: :patch`, with `<%= f.submit 'Guardar' %>` as the only mechanism that triggers a PATCH — no `data-action="blur->..."`, no debounce/`input`-event wiring on `f.text_field`/`f.text_area`/`f.select`, unlike notes-core's block editor.
- `spec/system/task_detail_spec.rb` "explicit Save persists edits, no autosave-on-blur" directly proves this behaviorally, not just structurally: one example fills in the description field, explicitly triggers a blur (`send_keys(:tab)`), and asserts `task.reload.description` is **still the old value** — a real negative assertion that would fail if any blur-triggered persistence existed. A second example confirms clicking "Guardar" does persist. Both ran green as part of the fresh 351/351 suite (real headless-Chrome browser interactions, not stubbed).

## Column-Move Re-Append — position uniqueness confirmed to hold, live-checked

- `Positionable#positioned_within`'s `before_validation` recomputes `position` as `(target_column.tasks.maximum(:position) || -1) + 1` fresh at save time whenever `position` is `nil` — and `move_to_selected_column` explicitly nils `position` only when the column genuinely changed, so a same-column no-op Save never touches position (confirmed by a dedicated request-spec example asserting position is unchanged when only editing description, with a sibling task present to detect any unintended reshuffle).
- The `[column_id, position]` DB-level **UNIQUE** index (`db/schema.rb`, unmodified since PR1) backstops this at the constraint layer regardless of application logic.
- Live-checked via the passing request spec `'moves the task to the selected column, re-appended at the end (position = nil re-append)'`, which seeds 2 pre-existing tasks in the *target* column before the move and asserts the moved task's new `position` equals the target column's post-move `maximum(:position)` — this is a genuine collision-adjacent scenario (a non-empty target column), not an empty-column edge case, and it passed cleanly with no `RecordNotUnique` raised.

## Turbo Stream Cross-Column DOM Relocation Fix (`9e1bcbb`) — confirmed structurally sound

- `app/views/tasks/_task.html.erb`: `<li id="<%= dom_id(task) %>" class="task-card">` — the DOM id Rails' `turbo_stream.remove(@task)` targets by default.
- `app/views/columns/_column.html.erb`: `<ul class="column__tasks" id="column-<%= column.id %>-tasks">` — matches exactly the append target string `"column-#{@task.column_id}-tasks"` used in `TasksController#task_render_streams`.
- `task_render_streams` correctly branches on `@task.saved_change_to_column_id?`: unchanged column → `turbo_stream.replace` (preserves in-place order, correct for a same-column edit); changed column → `turbo_stream.remove(@task)` + `turbo_stream.append` into the **new** column's `<ul>` (correct for a move, since `replace` cannot relocate a node across different parent containers).
- Confirmed via a real headless-Chrome system spec (`spec/system/task_detail_spec.rb` "changing the Column select and saving moves the task"), which visits the actual page, selects "In Progress", clicks "Guardar", and asserts the card is present inside the "In Progress" `.column` element by locating that container first (`find('.column', text: 'In Progress')`) — a genuine DOM-relocation assertion, not a database-only check. This example ran green as part of the fresh 351/351 suite.
- Minor gap (see SUGGESTION below): the system spec does not add an explicit assertion that the card is *absent* from the old "To Do" column's DOM after the move — the mechanism (`remove` targets a globally-unique DOM id, so it is structurally impossible for the card to remain in the old list once removed) makes this a very low-risk gap, not a correctness concern, but it would have made the regression-catching power of this specific test airtight rather than merely strong.

## "Eliminar tarea" Delete Flow

- `TasksController#confirm_delete`/`#destroy` reuse `delete_confirmations/_dialog` — confirmed via `git diff 4790666..HEAD -- app/views/delete_confirmations/` → **empty, 0 lines changed**. No new delete UI was added.
- `destroy` renders `[turbo_stream.remove(@task), turbo_stream.update('delete-dialog', ''), turbo_stream.update('task-detail-dialog', '')]` — explicitly closes **both** the delete-confirmation frame and the Task Detail modal frame it was opened from (a Task's "Eliminar tarea" link lives *inside* the still-open task-detail-dialog, so only clearing `delete-dialog` would leave the parent modal open, pointing at a now-deleted record).
- Confirmed live via `spec/system/task_detail_spec.rb` "'Eliminar tarea' deletes and closes the modal": opens the task, clicks "Eliminar tarea", confirms the dialog, then asserts both `page).to have_no_selector('.task-card__name', text: 'Revisar PR')` **and** `page).to have_no_selector('dialog[open]')` — a real DOM-state assertion that the modal is genuinely closed, not left open pointing at a deleted record. Ran green as part of the fresh full-suite run.

## Stimulus Controller Reuse — confirmed, zero new controllers

`git diff 4790666..HEAD -- app/javascript/controllers/` → **empty output** (confirmed live, matching the apply agent's claim precisely). The entire `app/javascript/` tree shows zero diff for this PR. `dialog_controller.js` is reused as-is for `task-detail-dialog`, exactly as it already was for `delete-dialog`.

## `WriteFailureHandling`/`PositionRetryable` Coverage on `update` — gap found, not fully as instructed

- **Code-level**: confirmed present and correctly wired. `TasksController` includes both `WriteFailureHandling` and `PositionRetryable` (unchanged from PR2), and `update` calls `save_with_position_retry!(@task)` — the identical call used by `create`. `write_failure_redirect_path` correctly falls back to `@task.board` when `@column` is `nil` (the `update`/`destroy`/`confirm_delete` actions never set `@column`), confirmed by reading the method's guard (`@column&.board || @task.board`).
- **Test-level**: **gap confirmed.** The two describe blocks that exercise `RecordNotUnique` retry (`"concurrent create race"`) and DB-level write failure (`"error handling on write failures"`) in `spec/requests/tasks_spec.rb` are **pre-existing from PR2** — confirmed via `git diff 4790666..HEAD -- spec/requests/tasks_spec.rb`, which shows these blocks (lines 59–108) are **not part of the WU3 diff** (the diff's first new hunk starts after line 108). Both blocks exclusively exercise `POST /columns/:id/tasks` (`create`); neither stubs `Task#save!` through a `PATCH /tasks/:id` (`update`) request. There is no test in this PR (or inherited from PR2) that would catch a regression specifically in `update`'s use of `save_with_position_retry!`/`WriteFailureHandling` (e.g., a future edit that accidentally reverted `update` to a plain `@task.save!`).
- **Disclosure check**: apply-progress's Phase 3 writeup does not mention this gap or attempt to address it — it is not disclosed as a known limitation anywhere in the apply-progress artifact. Given the task instructions explicitly called for the apply agent to "confirm/add" this coverage, and it was silently not added (not even disclosed as skipped), this is a genuine, undisclosed gap.
- **Severity assessment**: WARNING, not CRITICAL — `update` and `create` share the exact same generic `save_with_position_retry!(record)` method (parameterized purely by the passed record, no action-specific branching inside `PositionRetryable` itself), and this method's correctness is independently proven for `create`-style writes by the PR2 fix-pass's mutation-tested `RecordNotUnique`/`StatementInvalid` coverage (see PR2 post-fix report's Fix #3 above) plus the equivalent coverage already existing for `Block`/`Column`/`Board`. The risk of `update`'s invocation specifically breaking without being caught is low given this shared-implementation structure, but it remains an untested code path and an unfulfilled instruction, not a confirmed-safe deliberate deferral.

## Issues

### CRITICAL
None.

### WARNING
1. **`WriteFailureHandling`/`PositionRetryable` coverage on `TasksController#update` is missing and undisclosed.** The concerns are correctly included and `update` correctly calls `save_with_position_retry!(@task)`, but no request spec stubs a `RecordNotUnique` or `StatementInvalid` failure specifically through the `PATCH /tasks/:id` path — the existing "concurrent create race"/"error handling on write failures" describe blocks in `tasks_spec.rb` are pre-existing from PR2 and only exercise `create`. This was an explicit instruction to the apply agent ("confirm/add this") that was silently not fulfilled and not disclosed as a known gap in apply-progress. Low residual risk (shared generic implementation, already mutation-tested for `create`-style writes in the PR2 fix pass), but should be closed with a dedicated `update`-path test before or during WU4, and future apply-progress reports should explicitly disclose any instructed-but-skipped verification step rather than omitting it silently.

### SUGGESTION
1. `spec/system/task_detail_spec.rb`'s Column-move system spec asserts the card is present in the new "In Progress" column's DOM but does not add an explicit `have_no_selector` assertion that the card is absent from the old "To Do" column afterward. The `turbo_stream.remove`/`dom_id`-based mechanism makes this a structurally low-risk gap (a globally-unique DOM id cannot exist in two places at once), not a correctness concern, but adding the negative assertion would make this specific regression test airtight rather than merely strong.

## Verdict

**PASS.** 10/10 Phase 3 tasks complete and genuinely implemented, confirmed against real code, not merely the checkbox state. 351/351 tests green on independent fresh execution, Rubocop clean (116 files, 0 offenses), both re-run live. Diff accounting (9 files, +626/-26) matches apply-progress's own claim exactly.

RED-first TDD was independently verified by actually checking out and running specs at 2 of the 5 claimed RED commits in an isolated worktree — not merely reading commit diffs — and both produced genuinely distinct, substantively real failures (a live-demonstrated cross-board security gap for the guard pair; a missing-route error for the modal pair), followed by genuinely passing GREEN runs.

The cross-board task-move guard (3.5/3.6) — the highest-priority correctness item — is confirmed on all three fronts requested: the self-correction from `current_user.columns.find` to `@task.board.columns.find` is a real, isolated one-line diff in `245c33f` immediately following a RED commit that live-demonstrated the gap (a same-user, different-board move actually succeeding, 200 status, task moved); the final implementation at `HEAD` matches exactly `@task.board.columns.find(column_id)`, not a regressed weaker check; and the 3.5 test genuinely uses a column on a **different board owned by the same user**, materially distinct from (and additional to) this file's separate cross-*user* 404 tests.

Task Detail's Column select is genuinely scoped to the task's own board (verified both structurally and via a dedicated "does not offer another board's columns" test using a same-user different board). Explicit Save has no autosave/debounce path (verified via a real negative blur-then-check system-spec assertion). Column-move re-append was live-checked against a non-empty target column with no position collision. The turbo_stream remove+append fix is structurally sound (DOM ids verified to line up end-to-end) and proven via a real headless-browser system spec. "Eliminar tarea" reuses the existing delete-confirmation partial unchanged and genuinely closes the Task Detail modal on delete (verified via a `dialog[open]` absence assertion). Zero new Stimulus controllers were added, confirmed via an empty `git diff` on the controllers directory.

The one WARNING is a real, undisclosed test-coverage gap: `update`'s use of `WriteFailureHandling`/`PositionRetryable` is correctly wired in code but untested at the `update` action specifically, despite being an explicit apply instruction. This does not block the PR (low residual risk given the shared, already-proven generic retry implementation) but should be closed before or during WU4, and the silent-omission pattern should be called out so it isn't repeated.

**PR3 (WU3 task-detail) is safe to consider closed, with one follow-up test recommended (not blocking). Proceed to PR4 (WU4 boards-crud), based off `sdd/boards-core-02-board-view` tip `4790666` (sibling of WU3 per design.md's `WU1 -> WU2 -> {WU3, WU4}` merge-order note — NOT based off WU3's branch).**

---

# PR3 post-fix re-verify — boards-core (WU3 task-detail, frame-scoped write-failure fix pass)

**Branch**: `sdd/boards-core-03-task-detail`, based on `sdd/boards-core-02-board-view` tip `4790666` (linear chain — confirmed via `git merge-base sdd/boards-core-02-board-view sdd/boards-core-03-task-detail` = `4790666`; the tracker branch `sdd/boards-core` itself has NOT been fast-forwarded past `main`, so in practice each WU branches off the immediately preceding WU's tip, not off the tracker)
**HEAD**: `57fb22d` — `git log --oneline` confirms 5 new commits on top of the original PR3 verify tip `6f9d012`: `32ddf75`, `82c89d6`, `3eca3d0`, `7eadc2b`, `57fb22d`
**Trigger**: original PR3 verify PASSED (0 CRITICAL, 1 WARNING); a parallel 4R review fan-out subsequently found a genuine functional bug (Turbo Frame-scoped Save/Delete silently discarding failed writes) that the user approved fixing
**Mode**: Strict TDD (project-wide) — see TDD Discipline note below for a deviation found in this specific fix pass
**Verdict**: **PASS** — 0 CRITICAL, 2 WARNING (1 new, 1 minor process note), 0 blocking SUGGESTION. Both WARNINGs from the *original* PR3 verify (coverage gap on `TasksController#update`'s write-failure path, and the missing "absent from old column" system-spec assertion) are now independently confirmed CLOSED by this fix pass.

## Root fix verification — `WriteFailureHandling#handle_write_failure`

Read `app/controllers/concerns/write_failure_handling.rb` at HEAD directly:

```ruby
def handle_write_failure(exception)
  Log.warn('write action failed', message: exception.message, path: request.path, method: request.method)
  return render_write_failure_in_frame if turbo_frame_request?
  redirect_to write_failure_redirect_path, alert: WRITE_FAILURE_ALERT
end
```

- The branch is genuinely conditional on Rails' own `turbo_frame_request?` (keys off the `Turbo-Frame` header Turbo's frame JS adds automatically to any frame-scoped `fetch()`) — not a heuristic on controller/action name, so it cannot misfire for the wrong request shape.
- The non-frame fallback (`redirect_to write_failure_redirect_path, alert:`) is byte-for-byte the pre-fix behavior, confirmed still reachable and exercised: re-ran `spec/requests/boards_spec.rb`'s pre-existing "redirects with an alert and logs when board creation fails at the DB level" test in isolation (`bin/rspec spec/requests/boards_spec.rb -e "write failure"` → 1 example, 0 failures) and confirmed by reading `BoardsController`/`ColumnsController` — neither overrides `render_write_failure_in_frame`, and neither action is frame-scoped, so `Board`/`Column` creation write failures are provably unaffected by this fix.
- The concern's default `render_write_failure_in_frame` (reached only if a future frame-scoped action forgets to override it) still falls back to the same redirect rather than raising — a defensible "fail safe, not fail loud" default, documented inline.
- Confirmed `BlocksController` does **not** `include WriteFailureHandling` at all and was correctly left untouched — it already used a different, already-correct pattern (non-bang `#update` + `422` re-render of the same frame) per the concern's own header comment, so it was never subject to this bug and required no fix.

## In-place re-render correctness — including the edit-retention question

`TasksController#render_write_failure_in_frame` correctly dispatches on `action_name` (`update`/`destroy`) and re-renders `tasks/show`/`delete_confirmations/_dialog` with `status: :unprocessable_content` — confirmed both by static reading and by the passing request specs (`spec/requests/tasks_spec.rb:313-348`) which assert the exact status code, `expect(response).not_to be_redirect`, and the correct `turbo-frame id="..."` wrapper in the body.

**Edit-retention check (explicitly requested, not pre-existing test coverage):** `TasksController#update` calls `@task.assign_attributes(task_update_params.except(:column_id))` **before** `save_with_position_retry!(@task)` raises — so by the time the rescue path renders `tasks/show`, `@task`'s in-memory `name`/`description`/`column_id` already reflect the just-typed edit, not the stale DB row. This is asserted by the code path (`PositionRetryable#save_with_position_retry!` only calls `record.save!`, no reload in between) and was independently confirmed live: wrote a throwaway request spec that stubs `Task#save!` to raise, PATCHes with `name: 'Nuevo nombre EDITADO'`, and asserts the re-rendered response body contains the just-typed string — **passed** (1 example, 0 failures), then deleted the throwaway file (not part of the permanent suite). This is genuinely correct behavior, matching the inline code comment's claim.

**Gap found**: neither the fix agent's new request spec nor the new system spec actually assert this edit-retention behavior — `spec/requests/tasks_spec.rb:330` only checks `task.reload.name` (the **DB**, correctly still stale) and the system spec at `spec/system/task_detail_spec.rb:101-116` only checks the dialog stays open + error banner + DB unchanged, never that the typed value `'Revisar PR (listo)'` is still visible in the re-rendered form field. The behavior is real and correct (independently verified above), but it is untested — a future regression here (e.g., someone "simplifying" the rescue path to `render 'tasks/show'` without reusing the same `@task`) would not be caught by the current suite. **WARNING** (see Issues).

## Folders/Notes retrofit — regression risk (highest priority per instructions)

- `FoldersController#render_write_failure_in_frame` and `NotesController#render_write_failure_in_frame` both correctly `return super unless action_name == 'destroy'` (the only frame-scoped action in either controller), then recompute the exact same contents-aware `body_copy` their `confirm_delete` action already computes, and render with `status: :unprocessable_content` + `write_failed: true`.
- Ran the full **pre-existing, unmodified** `spec/requests/folders_spec.rb` and `spec/requests/notes_spec.rb` suites in isolation (not just as part of the full run): `bin/rspec spec/requests/folders_spec.rb spec/requests/notes_spec.rb` → **43 examples, 0 failures**. Every pre-fix test (inline creation, rename, contents-aware confirm_delete copy, cascade destroy, cross-user 404s, the original non-frame `redirect_to root_path` write-failure tests) still passes unmodified.
- Confirmed the new frame-scoped tests are genuinely additive, not replacements: `spec/requests/folders_spec.rb:143-157` and `spec/requests/notes_spec.rb:253-264` are new `it` blocks appended after the pre-existing "redirects ... when folder/note deletion fails" tests, which remain intact and still assert the plain (non-frame) `redirect_to(root_path)` path — proving both code paths (frame-scoped and not) are exercised and both pass.
- No `openspec/specs/notes-crud/spec.md` (the already-archived, merged spec) requirement language mentions redirect-vs-frame-render as a spec-level behavior — this was purely an implementation-level bug, not a violation of any documented requirement, so no spec drift/update is needed on the archived `notes-core` spec files.

## Root-cause claim (Turbo FrameController DOM replacement before `turbo:submit-end`) — fix coherence confirmed

The claim itself (Turbo's `FrameController` swaps the frame's DOM node before dispatching `turbo:submit-end` against it) is not independently verified against Turbo's internals, but the **fix built on top of that claim is internally coherent and behaviorally proven**:
- `dialog_controller.js#handleSubmitEnd` is unchanged (still only toggles `errorTarget.hidden = false`) — confirmed via reading the file; the fix does not remove or bypass this JS path, it adds a second, independent mechanism.
- Both `app/views/delete_confirmations/_dialog.html.erb` and `app/views/tasks/show.html.erb` now render the error `<p>` **without** the `hidden` attribute whenever `local_assigns[:write_failed]` is true — a genuinely server-rendered visibility toggle, not a CSS class name reused for cosmetics.
- The claim is falsifiable and was falsified/confirmed the way it should be: `spec/system/task_detail_spec.rb:101-116` is a **real headless-Chrome system spec** (`driven_by(:selenium_chrome_headless)`), not a request-spec proxy — it visits the actual page, fills the form, clicks "Guardar", and asserts `page.have_selector('.task-detail-dialog__error', text: 'No se pudo guardar')` is visible in the live DOM. This is exactly the class of assertion needed to prove a real-browser, real-Turbo-timing claim; a request spec alone (which never executes JS) could not have proven or disproven the DOM-replacement-before-event-dispatch claim either way. Ran green as part of the fresh 357/357 suite.

## The 3 other fixes — spot-checked against both test and code

1. **`3eca3d0` (blur wrong field)**: confirmed via `git show 3eca3d0` — a 1-line diff changing `find_field('task[description]').send_keys(:tab)`'s target from `.task-detail-form__input` (the Name field's CSS class) to the actually-edited `task[description]` field. Before the fix, the test blurred a field that was never filled in, so it passed for the wrong reason (there being no autosave anywhere) rather than proving no-autosave-on-blur specifically for the edited field. Genuine, meaningful correction.
2. **`7eadc2b` (old-column-absence assertion)**: confirmed via `git show 7eadc2b` — adds `to_do_column = find('.column', text: 'To Do'); expect(to_do_column).to have_no_selector('.task-card__name', text: 'Revisar PR')` immediately after the existing new-column-presence assertion. This closes exactly the SUGGESTION raised in the original PR3 verify report ("does not add an explicit assertion that the card is absent from the old column"). Directly verified this assertion is real and would catch a stale-duplicate regression (the mechanism it guards, `turbo_stream.remove`/`dom_id`, was already structurally sound, so this raises assertion strength rather than fixing a live bug).
3. **`57fb22d` (remove+append request-level pin)**: confirmed via `git show 57fb22d` — new request-spec example asserts `response.body` matches both `<turbo-stream action="remove" target="task_#{task.id}">` and `<turbo-stream action="append" target="column-#{in_progress.id}-tasks">` for a genuine cross-column PATCH. Read `TasksController#task_render_streams` to confirm the regex targets match the actual method's output shape exactly (`turbo_stream.remove(@task)` → `remove`/`task_<id>`; `turbo_stream.append("column-#{@task.column_id}-tasks", ...)` → `append`/`column-<id>-tasks`). This closes a real gap the original verify report implicitly noted was only proven at the DB/browser layers, never at the response-body layer — cheaper and more deterministic than the system spec for pinning this specific behavior.

## Full suite + lint — re-run live, not taken on claim

- `bin/rspec` (full suite): **357 examples, 0 failures** — matches apply-progress's claim exactly (351 baseline + 6 new: 3 `tasks_spec` + 1 `folders_spec` + 1 `notes_spec` + 1 system spec).
- `bundle exec rubocop`: **116 files inspected, 0 offenses** — matches apply-progress's claim exactly.
- `bin/rspec spec/requests/folders_spec.rb spec/requests/notes_spec.rb` in isolation: **43 examples, 0 failures** — confirms no cross-test pollution is masking a regression in the retrofitted, already-shipped controllers.
- `bin/rspec spec/requests/boards_spec.rb -e "write failure"` in isolation: **1 example, 0 failures**, and read to confirm it still asserts `redirect_to(root_path)` — confirms the non-frame-scoped fallback path is genuinely untouched.

## TDD discipline note on this specific fix pass

`git log` shows the fix commit (`32ddf75`) precedes the test commit (`82c89d6`) — implementation before regression coverage, not RED-first. This is a real deviation from the project's Strict TDD Mode. Mitigating factors: (a) this is a bug-fix pass responding to a review-discovered, root-cause-diagnosed issue (the user's brief describes a diagnostic system-spec screenshot preceding the fix, i.e. the RED evidence existed as an ephemeral diagnostic artifact, not as a committed spec), not new-feature development where RED-first is unambiguously the right workflow; (b) `apply-progress`'s own writeup does not claim RED-first discipline for this fix pass (unlike its explicit "TDD Cycle Evidence" table for the *original* WU3 pass) — so this is not a disclosure violation, just an undisclosed-but-visible process deviation; (c) full regression coverage landed in the very next commit, and the full suite is green. **WARNING**, not CRITICAL — flagged for process awareness, not because the resulting code/tests are wrong.

## Issues

### CRITICAL
None.

### WARNING
1. **Edit-retention on a failed Task Detail Save is correct but untested.** `TasksController#update`'s rescue path re-renders `tasks/show` with `@task`'s in-memory (unsaved) edits intact — genuinely correct behavior, confirmed live via a throwaway spec (see above) — but no test in the new suite (request or system) asserts the just-typed value is still visible in the re-rendered form. A future regression that discarded in-memory edits before the rescue-path render (e.g., an accidental `@task.reload` inserted anywhere in the rescue chain) would not be caught. Low urgency (behavior is correct today, and the fix's structure — assign-then-save-then-render-on-rescue — makes an accidental reload unlikely to be introduced casually), but should get a dedicated assertion (e.g., `expect(response.body).to include('Nuevo nombre')` in the existing frame-scoped-failure request spec) before or during WU4.
2. **Fix committed before its regression test (`32ddf75` before `82c89d6`), a real deviation from Strict TDD Mode.** Not a correctness problem — the fix is fully covered by the immediately-following test commit and the full suite is green — but it is a genuine process deviation worth naming so it isn't repeated on the next urgent bug-fix pass. `apply-progress` does not misrepresent this (it never claims RED-first for the fix pass), so this is not a disclosure violation.

### SUGGESTION
None outstanding — both SUGGESTION/WARNING items from the original PR3 verify report are now confirmed closed (see below).

## Original PR3 WARNING/SUGGESTION — re-checked, both now CLOSED

- **Original WARNING** ("`WriteFailureHandling`/`PositionRetryable` coverage on `TasksController#update` is missing and undisclosed"): **CLOSED.** `spec/requests/tasks_spec.rb:316-331` now stubs `Task#save!` to raise `ActiveRecord::StatementInvalid` through a real `PATCH /tasks/:id` request and asserts the rescue path fires correctly. (Residual, very minor: this specifically covers the `StatementInvalid`/frame-scoped path, not a `RecordNotUnique`-retry-on-`update` scenario the way `create`'s "concurrent create race" describe block does — but this was not what the original WARNING asked for, and the retry logic itself is the same generic, already-proven `PositionRetryable#save_with_position_retry!` used by `create`.)
- **Original SUGGESTION** ("Column-move system spec doesn't assert absence from the old column"): **CLOSED** by `7eadc2b` (see above).

## Verdict

**PASS.** All 5 fix-pass commits are genuine, correctly scoped, and independently verified against the actual code and a live re-run of the full suite (357/357) and Rubocop (116 files, 0 offenses) — not taken on claim. The root fix (`turbo_frame_request?` branch in `WriteFailureHandling`) is correct, the non-frame fallback is proven unaffected (Board/Column creation write-failure test re-run and confirmed still redirecting), and the frame-scoped in-place re-render genuinely preserves the user's unsaved edits (confirmed live, though this specific behavior is undertested — WARNING #1). The Folders/Notes retrofit onto already-merged, already-archived `notes-core` code is the highest-risk item per the task brief and is confirmed clean: all pre-existing specs pass unmodified, both in the full suite and in isolation, and no archived spec document contradicts the change (this was an implementation-level bug, not a spec violation). The root-cause claim about Turbo's DOM-replacement timing is not verified against Turbo's internals directly, but the fix built on it is coherent, and the regression is proven via a genuine real-browser system spec, not a request-spec proxy. The 3 minor test fixes (wrong-field blur, old-column-absence, remove+append pin) are all real, meaningful corrections, spot-checked against both the diff and the code they exercise. One process note (WARNING #2: fix-before-test ordering) is flagged for awareness, not because anything is broken.

**PR3 (WU3 task-detail) — original implementation + this fix pass — is safe to consider closed.**

### Next step: base structure has changed since the original PR3 verify

The original PR3 verify recommended basing PR4 (WU4 boards-crud) off `sdd/boards-core-02-board-view` tip `4790666`, per `tasks.md`'s documented sibling-branch shape (`WU1 -> WU2 -> {WU3, WU4}`). **That recommendation is now superseded.** Two independent reasons:

1. **Established practice in this repo is already a strict linear chain, not siblings off a shared point.** `git merge-base` confirms `sdd/boards-core-03-task-detail` is based on `sdd/boards-core-02-board-view`'s own tip (`4790666`), and the tracker branch `sdd/boards-core` itself has never been fast-forwarded past `main` — each WU branch in practice is created from the immediately preceding WU's tip, not from a shared tracker point. WU4 has not started yet, so there is no existing sibling branch to protect from "diff bleed" — the concern the tasks.md merge-order note was originally guarding against does not yet apply.
2. **WU4 (boards-crud) needs this exact fix.** Per `tasks.md`, WU4 adds `confirm_delete`/`destroy` for `BoardsController`/`ColumnsController`, reusing the same `delete_confirmations/_dialog` → `delete-dialog` Turbo Frame pattern that `TasksController`/`FoldersController`/`NotesController` already use. If WU4 branches off `4790666` (pre-fix), its new Board/Column delete confirmations would reintroduce the exact same silently-discarded-failure bug this pass just fixed, requiring either a third redundant fix or a merge/rebase before WU4 can ship safely.

**Recommendation: base PR4 (WU4 boards-crud) off `sdd/boards-core-03-task-detail` tip `57fb22d`** (this branch, post-fix), continuing the linear chain and inheriting the shared `WriteFailureHandling` fix so Board/Column delete confirmations get frame-scoped failure handling for free from the start, rather than needing it retrofitted a second time. `tasks.md`'s merge-order note should be updated to reflect this during WU4's apply phase.

---

# Verification Report — boards-core (PR4: WU4 boards-crud) — FINAL PR in the 4-PR chain

**Branch**: `sdd/boards-core-04-boards-crud` off `sdd/boards-core-03-task-detail` (tip `ed58326`, verified PASS above, including its post-fix frame-scoped `WriteFailureHandling` pass) off tracker `sdd/boards-core` off `main`
**HEAD**: `4ce278d` — confirmed via `git log --oneline` and `git merge-base sdd/boards-core-03-task-detail HEAD` = `ed58326`; 10 commits ahead (`7dada8a`→`0b6ed4d`→`96a9fd3`→`29e0b7a`→`2b7b6ae`→`e275ca8`→`97163eb`→`e82c1d9`→`136e151`→`4ce278d`)
**Mode**: Strict TDD — genuine RED-first throughout (RED commits show real failing counts: 13/29, 11/22, 2/4; each immediately followed by a GREEN commit with 0 failures)
**Verdict**: **PASS** — 0 CRITICAL, 2 WARNING, 1 SUGGESTION.

PR1, PR2 (+ post-fix), and PR3 (+ post-fix) already verified PASS — not re-verified from scratch here; regression coverage confirmed via the fresh 402/402 full-suite run below (includes every pre-existing PR1–PR3 spec) and a clean Rubocop run.

## Completeness

| Metric | Value |
|---|---|
| Tasks total (Phase 4, WU4 boards-crud) | 14 |
| Tasks complete | 14/14 `[x]` on disk in `tasks.md`, all confirmed against real code (not just checked off) |
| Tasks incomplete | 0 |
| `tasks.md` working-tree state | Clean, committed at `4ce278d` |

## Build & Tests Execution (fresh run, not trusted from apply-progress)

**Tests**: PASS — 402/402 (clean rerun)
```text
$ bin/rspec
............................................................................................................ [402 dots]
Finished in 27.15 seconds (files took 0.79726 seconds to load)
402 examples, 0 failures
```
Matches apply-progress's claimed figure exactly (357 PR3 baseline + 45 new WU4 examples).

**Rubocop**: PASS — 117 files inspected, 0 offenses.
```text
$ bundle exec rubocop
Inspecting 117 files
.....................................................................................................................
117 files inspected, no offenses detected
```
Matches apply-progress's claimed figure exactly.

## Scope Discipline — confirmed matching the claim

`git diff --stat ed58326..HEAD`:
```text
 .codegraph/.gitignore                 |   5 +
 app/assets/stylesheets/board_view.css |  50 ++++++-
 app/controllers/boards_controller.rb  |  95 ++++++++++--
 app/controllers/columns_controller.rb |  97 ++++++++++---
 app/controllers/tasks_controller.rb   |  32 ++++--
 app/views/boards/_board.html.erb      |  28 +++--
 app/views/columns/_column.html.erb    |  24 +++--
 app/views/tasks/_task.html.erb        |  30 ++++-
 config/routes.rb                      |  10 +-
 openspec/changes/boards-core/tasks.md |  46 +++++---
 spec/requests/boards_spec.rb          | 184 +++++++++++++++++++++++
 spec/requests/columns_spec.rb         | 168 ++++++++++++++++++++
 spec/requests/tasks_spec.rb           |  58 ++++++++
 spec/system/boards_crud_spec.rb       | 187 +++++++++++++++++++++++
 14 files changed, 941 insertions(+), 73 deletions(-)
```
Matches apply-progress's accounting (13 tracked files + the trivial `.codegraph/.gitignore` hygiene add it separately disclosed). Confirmed `git diff --stat ed58326..HEAD -- app/javascript/controllers/` **and** `app/models/concerns/positionable.rb` **and** `app/controllers/concerns/position_retryable.rb` are all **empty output** — zero new/modified Stimulus controllers, and `Positionable`/`PositionRetryable` are genuinely untouched by this PR. Scope discipline holds.

## Contents-Aware Delete Copy — semantics verified by reading the controller code directly, not trusted from passing tests

Per instructions, read `BoardsController#board_delete_copy` and `ColumnsController#column_delete_copy` directly rather than inferring correctness from green specs:

```ruby
# boards_controller.rb
def board_delete_copy
  task_count = current_user.tasks.where(board_id: @board.id).count
  ...
end

# columns_controller.rb
def column_delete_copy
  task_count = @column.tasks.count
  ...
end
```

- **Board's count is genuinely TASKS summed across ALL its Columns, not column count.** `current_user.tasks.where(board_id: @board.id)` queries the `tasks` table directly (Task carries a denormalized `board_id`, backfilled from `column.board` since PR1) with a single aggregate `COUNT` — this is architecturally incapable of returning a column count, since `Column` is never touched in this query at all. Confirmed against the exact spec scenario (`spec/requests/boards_spec.rb` "when the board has 2 columns containing 3 and 2 tasks respectively" → asserts the literal string "...sus 5 tareas...", i.e. 3+2, not "2" which a column-count bug would have produced) and separately against a real headless-browser system-spec assertion (`spec/system/boards_crud_spec.rb` "shows the cascade copy with the TOTAL task count summed across columns"). Both pass against the fresh 402/402 run.
- **Column's count is its own direct task count** (`@column.tasks.count`, a single query, no denormalization needed since `Column has_many :tasks` directly) — confirmed against `spec/requests/columns_spec.rb` "when the column has 4 tasks".
- **Task's `confirm_delete` is unchanged from WU3** — always the plain leaf copy (`PLAIN_DELETE_COPY`), since a Task has no children. No code change was needed or made.
- **N+1 safety**: Board's aggregate query avoids the N+1 a naive `@board.columns.sum { |c| c.tasks.count }` would cause (one query per column) — confirmed by reading the query shape directly (single `WHERE board_id = ?` aggregate, no per-column loop).

**Conclusion: the exact semantic requested is confirmed correct by direct source inspection — Board's count is genuinely N tasks summed across all columns (verified architecturally impossible to be a column count, not merely happens to match in the tested scenario), Column's count is its own task count.**

## Task Rename vs. Modal Save Discrimination — verified airtight for real traffic, one confirmed (non-blocking) edge case for crafted requests

Read `TasksController#update`/`#task_detail_dialog_close_stream`/`#move_to_selected_column` directly, and independently confirmed Rails' `params.expect` semantics via a live `bin/rails runner` check (not assumed):

```text
no column_id key at all:           key?(:column_id)=false  value=nil
column_id present but blank string: key?(:column_id)=true   value=""
column_id present but nil:          key?(:column_id)=true   value=nil
```

- **The discrimination signal is `task_update_params.key?(:column_id)`**, which genuinely distinguishes "was this key submitted at all" from "was it blank" — confirmed live, not assumed from Rails documentation.
- **View-level confirmation, read directly**: the card's inline rename form (`app/views/tasks/_task.html.erb` → `folders/_inline_form` with `field_name: 'task[name]'`) renders exactly one `text_field_tag` for `task[name]` — no hidden `column_id` field anywhere in that partial (confirmed by reading `app/views/folders/_inline_form.html.erb`, which is fully generic/record-agnostic and only emits the one field it's given). The modal Save form (`app/views/tasks/show.html.erb`) always renders `f.select :column_id, @task.board.columns.map {...}` — an HTML `<select>` always submits a value on form submission (never omits the key), and `@task.board.columns` is never empty (every Board is seeded with 3 columns on creation, PR1). So for every real request the actual app UI can produce, the discrimination is exact and non-overlapping.
- **Move-guard side confirmed safe regardless of key presence**: `move_to_selected_column` checks `task_update_params[:column_id].blank?` FIRST and returns early — both the "key absent" and "key present but blank/nil" cases evaluate `blank?` as `true`, so neither can ever reach `@task.board.columns.find(...)`. A blank/absent `column_id` can never trigger an unintended column move, confirmed by reading the guard clause directly.
- **Confirmed via a real request spec** (`spec/requests/tasks_spec.rb` "PATCH /tasks/:id via context-menu Renombrar") that the actual rename payload (`{ task: { name: 'Revisar PR (v2)' } }`, no `column_id` key) produces a response **without** `target="task-detail-dialog"` — genuinely distinct from the modal Save path, not merely asserted.
- **Live-tested edge case (crafted request, not reachable via the app's own UI)**: wrote and ran a throwaway request spec (not committed) sending `{ task: { name: 'Crafted', column_id: '' } }` — a payload shape the real UI never produces (the rename form has no `column_id` field at all; the modal's `<select>` never submits a blank value). Result: the task's name updates correctly, the task's `column_id` is genuinely unchanged (move-guard correctly no-ops on the blank value), but the response **does** include `target="task-detail-dialog"` — i.e., a crafted request with an explicit-but-blank `column_id` key is classified as the modal-Save path by the `key?` check and triggers an unconditional close-dialog stream targeting a frame that was never open. This is a confirmed, real edge case, not hypothetical.

**Severity assessment**: **SUGGESTION, not WARNING/CRITICAL.** No data-integrity or authorization impact (the move-guard's independent `blank?` check keeps the column reassignment side fully safe regardless of this discrimination signal); at worst, an out-of-band `turbo_stream.update('task-detail-dialog', '')` is sent for a frame that isn't rendered on the page in the card-rename context, which Turbo Streams handle as a silent no-op (updating a target id absent from the current DOM does nothing, does not error). The payload required to trigger it cannot be produced by clicking through the actual UI. Worth a `.present?` check instead of `.key?` (or a one-line comment) for full airtightness, but non-blocking.

## Frame-Scoped Write-Failure Handling — new Board/Column actions confirmed using the FIXED mechanism, not the old broken redirect-based one

This was the highest-priority check per instructions, given PR3's history of a real bug here (redirect-based write-failure handling silently discarding frame-scoped writes). Verified directly, not trusted from apply-progress's claim:

- **Both `BoardsController` and `ColumnsController` override `render_write_failure_in_frame`** (not left at `WriteFailureHandling`'s default redirect-based fallback), each re-rendering `delete_confirmations/dialog` with `status: :unprocessable_content` and a `write_failed: true` local — structurally identical to `TasksController`'s already-fixed pattern and `FoldersController`/`NotesController`'s PR3 post-fix pattern. Read directly in both controllers, not inferred.
- **The branch condition itself (`turbo_frame_request?` in `WriteFailureHandling#handle_write_failure`) is the same shared, already-fixed method from PR3's post-fix pass** — confirmed via `git diff ed58326..HEAD -- app/controllers/concerns/write_failure_handling.rb` → **empty output**, i.e. WU4 did not need to touch this file at all; it correctly inherited the fix by branching off WU3's post-fix tip, exactly as the PR3 verify report recommended.
- **Confirmed via real request specs simulating the `Turbo-Frame` header** (not just source reading) for BOTH new resources:
  - `spec/requests/boards_spec.rb` "re-renders the delete-dialog frame in place with a non-2xx status when frame-scoped, instead of redirecting" — asserts `:unprocessable_content`, `not_to be_redirect`, body includes `turbo-frame id="delete-dialog"`, and `Board.exists?(board.id)` is still `true` (write genuinely rolled back, frame genuinely re-rendered in place). Ran green in the fresh 402/402 suite.
  - `spec/requests/columns_spec.rb` — identical shape, identical assertions, for `Column`.
- **Confirmed the non-frame-scoped fallback (Board/Column rename, which is NOT frame-wrapped, mirroring Folder/Note rename) is untouched and still correctly redirects**: `spec/requests/boards_spec.rb`/`columns_spec.rb` "redirects with an alert and logs when board/column rename fails at the DB level" — both assert `redirect_to(root_path)`/`redirect_to(board_path(board))`, both green.

**Conclusion: the new Board/Column frame-scoped delete-confirmation actions correctly and provably use the PR3-fixed `turbo_frame_request?` mechanism — inherited for free by branching off the post-fix WU3 tip, requiring zero changes to `WriteFailureHandling` itself. No regression to the old broken redirect-based path for any frame-scoped action in this PR.**

## Cross-User Authorization Sweep — verified with one real, non-blocking gap found

- **Code-level: confirmed zero raw `Model.find` anywhere.** `rg -n "Board\.find|Column\.find|Task\.find" app/controllers/` → **no output**. Every lookup across all 3 controllers goes through `current_user.boards`/`.columns`/`.tasks`, confirmed by reading each `before_action` (`set_board`, `set_board_with_children`, `set_column`, `set_column_with_tasks`, `set_task`) directly.
- **The specific WU3 coverage gap this PR claims to have closed**: apply-progress states task 4.11 "closed a WU3 coverage gap (`PATCH /tasks/:id` cross-user was never directly tested, only `show`/`destroy` were)". Confirmed genuine: `spec/requests/tasks_spec.rb`'s "PATCH /tasks/:id for another user's task" describe block (lines 170–179) is new in this PR's diff (`git diff ed58326..HEAD -- spec/requests/tasks_spec.rb` shows it as an added hunk), and it did pass immediately on the first RED→GREEN write (not a fix cycle) — consistent with the claim that `set_task`'s scoping was already correct, only untested at this specific action.
- **Test-level: a real, newly-confirmed gap exists for `GET /tasks/:id/confirm_delete`.** Board and Column both carry a dedicated cross-user test for their `confirm_delete` action (`spec/requests/boards_spec.rb` "returns 404 viewing another user's delete confirmation"; `spec/requests/columns_spec.rb` "returns 404 viewing another user's column delete confirmation"), but **no equivalent test exists for Task's `confirm_delete`** (`rg -n "confirm_delete_task_path" spec/requests/tasks_spec.rb` → only 1 hit, the same-user "renders the plain...copy" test; zero cross-user hits). This contradicts apply-progress's task 4.11 description, which claims cross-user coverage "for all three resources" across "update/destroy/confirm_delete".
  - **Risk assessment: low, code is safe.** `TasksController`'s `before_action :set_task, only: %i[show update destroy confirm_delete]` runs the exact same `current_user.tasks.find` scoping for `confirm_delete` as it does for `show` — and `show`'s cross-user 404 IS tested (`spec/requests/tasks_spec.rb:153`, pre-existing from WU3). Since `confirm_delete` shares the identical before_action/scoping expression with an already-tested sibling action (not a separately-implemented lookup), the actual production code is provably safe by construction, not merely by inference — but the specific action is untested, which is a genuine gap relative to apply-progress's claim and relative to the Board/Column parity this PR was supposed to establish.

## Board/Column/Task Rename via Context Menu — confirmed genuinely distinct code paths where needed, correctly shared where safe

- `BoardsController#update` / `ColumnsController#update` are dedicated, standalone actions — no shared/reused logic with any other flow, confirmed by direct reading.
- `TasksController#update` is deliberately the SAME action serving both the modal Save and the card rename (see discrimination analysis above) — this was a genuine, disclosed design decision (not a pre-specified design.md item), and it is correctly NOT gated on `turbo_frame_request?`/`Turbo-Frame` header (apply-progress discloses this was a rejected earlier candidate, since none of WU3's existing modal-Save specs simulate that header and gating on it would have broken 351+ passing regression tests) — confirmed the actual signal used (`column_id` key presence) is backward-compatible with every pre-existing modal-Save request spec, all of which explicitly include `column_id` in their params (verified via `rg -n "column_id:" spec/requests/tasks_spec.rb`, every modal-Save-shaped test includes it).

## Cascade Delete — verified via real DB-count assertions, not mocked

- `spec/requests/boards_spec.rb` "cascades: destroys the board, its columns, and their tasks": `expect { delete board_path(board) }.to change(Board, :count).by(-1).and change(Column, :count).by(-3).and change(Task, :count).by(-6)` — a genuine multi-model DB-count assertion (3 columns × 2 tasks each, seeded via `create_list`), not a mock/stub. Ran green in the fresh suite.
- `spec/requests/columns_spec.rb` "cascades: destroys the column and its tasks": `change(Column, :count).by(-1).and change(Task, :count).by(-2)`, plus a sibling test confirming the board and its OTHER columns/tasks are untouched (`board.columns.count` still `2`) — a genuine partial-cascade-scope check, not just "something got deleted".
- Both cascades are enforced purely at the model layer (`Board has_many :columns, dependent: :destroy` / `Column has_many :tasks, dependent: :destroy`, both unmodified since PR1, confirmed via the earlier empty diff on `app/models/concerns/positionable.rb`/model files not appearing in this PR's diff stat) — no controller-level cascade code exists, matching the design. `set_board_with_children`/`set_column_with_tasks` eager-load before the cascade purely to keep Bullet N+1-clean, not to implement the cascade itself — confirmed by reading both methods directly.
- **Cancel leaves data untouched**: confirmed via both a request-spec-level "confirm request never sent" check (`get confirm_delete_board_path(board)` does not change `Board.count`) and a real headless-Chrome system-spec scenario (`spec/system/boards_crud_spec.rb` "leaves the column and its tasks untouched when the dialog is cancelled" — opens the dialog, clicks Cancelar, asserts `Column.exists?`/`Task.exists?` both still `true`).

## Hover-Target DOM Bug Fix — verified structurally sound, real hover-then-click interaction confirmed

- **CSS fix confirmed correctly scoped**: `app/assets/stylesheets/board_view.css` — `.column__header:hover .column__actions, .column__header:focus-within .column__actions { opacity: 1; }` (lines 77–80) is scoped to `.column__header` (a small, header-sized element), not `.column` (the tall, full-height card that also contains the task list) — confirmed by reading the CSS directly, matching the bug description exactly (hovering the wide/tall `.column` card's center previously landed over the task-list area, never the narrower header).
- **The system spec genuinely exercises real hover-then-click, not a workaround that bypasses the hover interaction**: `spec/system/boards_crud_spec.rb`'s `open_context_menu(row)` helper calls `row.hover` (a real Capybara/Selenium mouse-move simulation against whatever element is passed in) followed by `row.find('.context-menu__trigger').click`. For Column-scoped tests, the caller explicitly narrows the target to the header first (`header = column.find('.column__header'); open_context_menu(header)`) — this is hovering the CORRECT, narrower element per the CSS fix, not skipping the hover step or clicking a non-hover-gated trigger directly. Board and Task rows don't need this narrowing since their hoverable containers are already header/row-sized (not tall multi-child cards), confirmed by reading `_board.html.erb`/`_task.html.erb`'s structure (both wrap the context-menu trigger directly inside the same element the hover CSS rule targets).
- **Confirmed the driver is real, not `:rack_test`**: `driven_by(:selenium_chrome_headless)` at the top of the spec file — genuine browser hover/CSS pseudo-class evaluation, not a headless request-only driver that would trivially "pass" without exercising `:hover` at all.
- **All 3 example groups in the "rename via context menu" describe block passed in the fresh 402/402 run** (board, column, task), including the specific regression this fix targets.

## `PositionRetryable`/`Positionable` Scope Discipline — confirmed untouched

`git diff --stat ed58326..HEAD -- app/models/concerns/positionable.rb app/controllers/concerns/position_retryable.rb` → **empty output**, confirmed live. No position-affecting logic exists anywhere in this PR's rename/delete code — `update` actions never touch `position` (confirmed by reading `BoardsController#update`/`ColumnsController#update`, both call `.update!(name-only params)`), and `destroy` actions never reassign positions of sibling records. Scope discipline holds.

## Issues

### CRITICAL
None.

### WARNING
1. **Documentation drift: `tasks.md`'s Phase 4 header (and `apply-progress`) both still claim PR4 is "based on PR2 tip `4790666`" (sibling of WU3), but this is factually stale.** `git merge-base sdd/boards-core-03-task-detail HEAD` conclusively confirms PR4 is actually based on `sdd/boards-core-03-task-detail`'s post-fix tip `ed58326` — the linear-chain base the PR3 post-fix verify report explicitly recommended (specifically so Board/Column delete confirmations would inherit the frame-scoped `WriteFailureHandling` fix "for free," which they did — confirmed above) and explicitly flagged as a to-do: *"`tasks.md`'s merge-order note should be updated to reflect this during WU4's apply phase."* That update was never made — `tasks.md:78-79` still reads "based on PR2 tip `4790666` ... (sibling of WU3, not stacked on it)". Functionally harmless (the actual code correctly inherited the fix, verified above via the empty `write_failure_handling.rb` diff), but the written record misrepresents the real dependency chain and should be corrected before archive so the chain's history is accurate.
2. **Untested cross-user coverage gap: `GET /tasks/:id/confirm_delete` has no dedicated cross-user 404 test**, unlike its Board/Column siblings which both do. `apply-progress` claims task 4.11 covers cross-user 404s "on update/destroy/confirm_delete for all three resources" — true for Board and Column, not fully true for Task (only `show`/`update`/`destroy` have dedicated cross-user tests; `confirm_delete` does not). The production code is confirmed safe by construction (the `set_task` before_action applies the identical `current_user.tasks.find` scoping to `confirm_delete` as it does to the already cross-user-tested `show` action — verified by reading the before_action's `only:` list directly), so this is a coverage-completeness/claim-accuracy gap, not a live vulnerability. Recommend a one-line follow-up test before archive for full three-resource parity.

### SUGGESTION
1. **Confirmed (live-tested) edge case in the task-rename/modal-Save discrimination**: a crafted `PATCH /tasks/:id` request with `task[column_id]` present but blank (e.g. `column_id: ''`) — a payload shape the real app UI can never produce (the card-rename form has no `column_id` field at all; the modal's `<select>` never submits a blank value since every board always has ≥1 seeded column) — is classified by `task_update_params.key?(:column_id)` as the modal-Save path and triggers an unconditional `turbo_stream.update('task-detail-dialog', '')`, even when no such dialog was open. No functional or security impact: the independent `move_to_selected_column`'s `.blank?` check keeps the actual column-reassignment fully safe regardless (verified live: the task's `column_id` did not change), and a Turbo Stream `update` targeting a frame id absent from the current DOM is a silent no-op. Non-blocking; a `.present?` check instead of `.key?` (or a one-line code comment) would make the discrimination airtight against hand-crafted requests too, not just real UI traffic.

## Verdict

**PASS.** 14/14 Phase 4 tasks complete and genuinely implemented, confirmed against real code, not merely the checkbox state. 402/402 tests green on independent fresh execution (357 PR3 baseline + 45 new, including every pre-existing PR1–PR3 regression spec), Rubocop clean (117 files, 0 offenses), both re-run live rather than trusted from the apply report.

The contents-aware delete copy's exact semantic was verified by reading the controller code directly, not inferred from passing tests: Board's cascade count (`current_user.tasks.where(board_id: @board.id).count`) is architecturally a tasks-summed-across-all-columns aggregate, incapable of degrading into a column count; Column's count (`@column.tasks.count`) is its own direct task count. The Board/Column/Task rename-via-context-menu discrimination is genuinely distinct where it needs to be (Board/Column `update` are standalone actions) and correctly, deliberately shared where safe (Task's `update` serves both the modal Save and the card rename, discriminated by `column_id` key presence) — confirmed airtight for every payload shape the real UI can produce, with one confirmed-but-harmless edge case for hand-crafted requests (SUGGESTION #1). The highest-priority check per instructions — frame-scoped write-failure handling on the NEW Board/Column delete-confirmation actions — is confirmed to genuinely and provably use the PR3-fixed `turbo_frame_request?` mechanism, inherited for free (zero diff on `write_failure_handling.rb`) by correctly branching off WU3's post-fix tip rather than the stale PR2 sibling point; both the frame-scoped in-place re-render and the untouched non-frame-scoped redirect fallback are proven via real request specs simulating the `Turbo-Frame` header. Cross-user authorization is enforced with zero raw `Model.find` calls anywhere in the 3 controllers (grep-confirmed), and the specific WU3 gap this PR claims to close (`PATCH /tasks/:id` cross-user) is genuinely closed — but a real, parallel gap was found and is not disclosed anywhere in apply-progress: `GET /tasks/:id/confirm_delete` lacks the cross-user test its Board/Column siblings both have (WARNING #2; code itself is safe, verified by construction). Cascade delete is proven via real multi-model DB-count assertions (`change(Board, :count).by(-1).and change(Column, :count).by(-3).and change(Task, :count).by(-6)`), not mocked. The self-reported hover-target DOM bug fix is structurally sound (CSS scoped to `.column__header`, not the tall `.column` card) and the system spec genuinely exercises a real hover-then-click interaction via `driven_by(:selenium_chrome_headless)`, not a workaround. `PositionRetryable`/`Positionable` are confirmed completely untouched by this PR (empty diff), consistent with WU4's rename/delete-only scope.

Two non-blocking WARNINGs were found: a stale "based on PR2" claim in `tasks.md`/`apply-progress` that should say "based on WU3's post-fix tip `ed58326`" (functionally harmless — the fix WAS correctly inherited — but the written dependency-chain record is wrong and was explicitly flagged as a WU4 to-do that got missed), and an untested (but code-safe) cross-user gap on Task's `confirm_delete`. Neither blocks archive on its own, but both should be closed (a docs fix + one follow-up test) before or as part of archiving this change, since this is the final PR in the chain and both gaps are cheap to close now versus after archive.

**PR4 (WU4 boards-crud) is safe to consider closed, with two non-blocking follow-ups recommended (tasks.md dependency-chain doc correction; one cross-user `confirm_delete` test for Task) before final archive. This completes all 4 PRs of the `boards-core` change (47/47 tasks across WU1–WU4) — ready for `sdd-archive` once the two follow-ups are addressed or explicitly waived by the user.**

---

# FULL-CHAIN FINAL VERIFY — boards-core (all 4 PRs, entire change)

**Date**: 2026-07-10
**Branch**: `sdd/boards-core-04-boards-crud` (tip)
**HEAD confirmed via `git log`**: includes `593a02e`, `3872b0b`, `a12c362`, `1e0fb30`, `74fb10c`, `fcbcb57` (all present, in that history order, most-recent-first: `593a02e docs(sdd): record verify report for boards-core PR4 boards-crud (PASS)` sits atop `fcbcb57`).
**Merge-base vs `main`**: `55e57232dcd73c59bb5340caa42669b745224ca8`, 54 commits ahead.

This is the final gate before `sdd-archive`. Per instructions, PR1–PR4 are treated as already independently verified (not re-verified from scratch); this pass focuses on (1) confirming the PR4 fix-pass commits are genuine, (2) a fresh full-repo live test/lint run, (3) a full spec-vs-implementation cross-check across all 5 delta spec files looking for anything that fell through a PR boundary, (4) tasks.md completeness, (5) cross-cutting regression on shared concerns, (6) scope discipline on the cumulative diff.

## 1. PR4 fix-pass commits — all confirmed genuine

Read each commit's diff directly (not trusted from apply-progress claims):

- **`3872b0b` test(tasks): cross-user 404 for `confirm_delete`** — adds `GET /tasks/:id/confirm_delete for another user's task`, asserting `:not_found` and that the response body excludes the other user's task name. Mirrors the existing Board/Column pattern exactly. Genuine.
- **`a12c362` test(tasks): write-failure test for context-menu rename** — stubs `Task#save!`... actually `Task#save` via `allow_any_instance_of(Task).to receive(:save!)` raising `ActiveRecord::StatementInvalid`, asserts a **plain redirect** (`redirect_to(board_path(column.board))`, not `:unprocessable_content`), `flash[:alert]` present, `Log.warn` received. Correctly exercises the non-frame-scoped branch (no `Turbo-Frame` header sent), distinct from the frame-scoped modal-Save failure test that already existed. Genuine and correctly targeted — confirms this test would fail without the correct branch selection in `WriteFailureHandling#handle_write_failure` (the plain-rename path must NOT take the frame branch).
- **`1e0fb30` test(boards-crud): system spec, Task delete-cancel** — real Capybara flow: opens context menu on a task card, clicks "Eliminar", asserts the `.delete-dialog` opens, clicks `.delete-dialog__cancel`, asserts the dialog closes and `Task.exists?(task.id)` is still `true`. This is the exact scenario spec.md's boards-crud "Cancelling the dialog leaves data untouched" describes (written specifically about a Task), previously only covered for Board/Column. Genuine, closes a real spec-scenario gap.
- **`74fb10c` docs**: corrects tasks.md's Phase 4 header to say PR4 is based on PR3's post-fix tip `ed58326` (confirmed via `git merge-base sdd/boards-core-04-boards-crud sdd/boards-core-03-task-detail` == `ed58326`), not the stale "PR2 tip `4790666`" claim. Matches reality — verified the merge-base command directly.
- **`fcbcb57` refactor: `DeleteConfirmable#cascade_delete_copy(count, noun)` extraction** — read the full diff. All 4 call sites converted:
  - `BoardsController#board_delete_copy`: `cascade_delete_copy(task_count, 'tareas')` — was `return PLAIN_DELETE_COPY if task_count.zero?` + inline string. **Byte-identical output**: the extracted method does exactly `return PLAIN_DELETE_COPY if count.zero?; "Esta acción también eliminará sus #{count} #{noun}. No se puede deshacer."` — same string template, same zero-check, same `PLAIN_DELETE_COPY` constant reused.
  - `ColumnsController#column_delete_copy`: same pattern, `cascade_delete_copy(task_count, 'tareas')`.
  - `FoldersController#confirm_delete` and `FoldersController#render_write_failure_in_frame` (the "x2" call sites): both replaced their inline zero-check + string interpolation with `cascade_delete_copy(@folder.notes.count, 'notas')`. Same template, same noun placement, same output shape.
  - Confirmed byte-identical at runtime, not just by inspection: the full suite (405/405, see below) includes the pre-existing exact-string assertions for all 4 call sites (Board/Column cascade-copy specs in `boards_spec.rb`/`columns_spec.rb`, Folder's in `folders_spec.rb`/existing write-failure specs) — **none of these assertions were modified by the refactor commit** (`git show --stat fcbcb57` touches zero spec files), and all still pass. This is the strongest possible evidence of byte-identical output: the same string-literal assertions, unmodified, still green after the extraction.

## 2. Full suite live run — reconfirmed, matches claims exactly

```
bin/rspec            → 405 examples, 0 failures  (fix agent claimed 405/405 — MATCH)
bundle exec rubocop  → 117 files inspected, no offenses detected  (fix agent claimed 117/0 — MATCH)
```

Both re-run live in this session, not trusted from apply-progress.

## 3. Full-chain spec compliance — all 5 delta spec files read and cross-checked

Read `boards-data-model/spec.md`, `board-view/spec.md`, `task-detail/spec.md`, `boards-crud/spec.md`, `app-shell/spec.md` (MODIFICATION delta) in full and mapped every requirement/scenario to a runtime-passing test.

**boards-data-model** (7 requirements, PR1-owned, trusted per instructions as already independently verified — model specs for Board/Column/Task/Positionable/User all ran green in the fresh 405/405 run): compliant.

**board-view** (6 requirements): 5 of 6 fully covered with passing tests —
- Columns render left-to-right in position order: `boards_spec.rb` + `board_view_spec.rb` (system). Covered.
- Column header shows name/count/overflow: `boards_spec.rb` "renders each column header with its task count badge". Covered.
- Task cards render in position order: `boards_spec.rb` "renders task cards in position order within their column". Covered.
- Add-column affordance appends: `boards_spec.rb` + `board_view_spec.rb` "appends a new column at the end of the row". Covered.
- New board seeds 3 starter columns: `boards_spec.rb`/`board_view_spec.rb` "creates a board... seeded with 3 starter columns". Covered.
- Inline quick-add for task cards: `tasks_spec.rb` "creates a name-only task with a blank description, appended at the end" + `board_view_spec.rb` system spec. Covered.
- **GAP FOUND**: "A board can be emptied of all columns" (scenario: *GIVEN a Board with only its 3 seeded Columns, all empty of Tasks / WHEN the user deletes all 3 Columns / THEN the Board persists with 0 Columns and no error occurs*) has **no covering automated test anywhere in the suite** — confirmed via targeted search across `spec/requests/columns_spec.rb`, `spec/system/boards_crud_spec.rb`, `spec/system/board_view_spec.rb`, `spec/models/board_spec.rb`: zero tests delete all 3 seeded columns and assert the board still exists/renders with 0 columns. This is exactly the kind of cross-PR-boundary gap the instructions asked to hunt for (matching notes-core's note-title-inline-edit precedent) — the individual mechanics (single-column cascade delete, board with 0 columns rendering) are each tested in isolation, but the specific "empty it all the way to zero" scenario from spec.md was never assembled into one test across any of the 4 PRs.
  - **Live-verified safe (not just theorized)**: ran a direct `bin/rails runner` check in a rolled-back transaction — created a board (3 seeded columns), called `board.columns.destroy_all`, confirmed `board.columns.count == 0` and `Board.exists?(board.id) == true` afterward, no exception raised. `app/views/boards/show.html.erb` has no minimum-column branch (`render partial: ..., collection: @board.columns` on an empty collection renders nothing, no error), and `Board` has no `validates :columns, presence: true` or similar. The code path is safe by construction, same class of finding as the already-fixed Task `confirm_delete` gap.
  - Per the hard verification rule ("a spec scenario is compliant only when a covering test passed at runtime"), this is a genuine **CRITICAL** finding — not because the app is broken, but because the spec scenario has zero runtime proof anywhere in the 4-PR chain, and this final full-chain pass exists specifically to catch exactly this shape of gap before archive.

**task-detail** (5 requirements): all fully covered — modal pre-filled (`tasks_spec.rb` GET + `task_detail_spec.rb` system), Column select scoped to own board (`tasks_spec.rb` "does not offer another board's columns"), changing+saving moves task (`tasks_spec.rb` + system spec "moves the task into the newly selected column"), saving without changing column leaves it unchanged (`tasks_spec.rb` "updates name and description... without touching the column", explicitly asserts `column_id` unchanged), persistent delete link (`tasks_spec.rb` confirm_delete/destroy + system spec "destroys the task and closes the dialog"). Compliant.

**boards-crud** (6 requirements): all fully covered, including the two scenarios closed by this fix pass — Task's `confirm_delete` cross-user 404 (`3872b0b`) and Task's delete-cancel (`1e0fb30`). Cross-board task-move validation covered by `tasks_spec.rb`'s "PATCH /tasks/:id cross-board move guard" block, which explicitly asserts both the 404 AND `task.reload.column_id` unchanged — matches the spec scenario's "update is rejected and T's column_id is unchanged" wording precisely. Compliant.

**app-shell** (MODIFIED delta, 1 requirement, 2 scenarios): both covered — `boards_spec.rb` "renders no placeholder text and an empty list with no boards" (covers the 0-boards scenario, distinct from the board-view gap above — this one IS tested) and the "shows both Board rows" case covered across the `GET /boards/:id` and sidebar rendering specs. Compliant.

**Total across all 5 files**: 22 requirements, ~35 scenarios. 34/35 have runtime-passing covering tests. 1 scenario (board-view's "board can be emptied of all columns") has zero covering test, verified safe by direct runtime inspection but not proven by an automated test.

## 4. tasks.md completeness

`grep -c '^\- \[x\]'` → 47. `grep -c '^\- \[ \]'` → 0. All 47 tasks across all 4 phases marked complete, no unchecked items. The `74fb10c` doc correction (PR4's actual base is `ed58326`, not the stale `4790666` claim) is confirmed accurate against `git merge-base` and is now consistent with reality.

## 5. Cross-cutting regression on shared concerns

Full repo suite (405/405, above) already includes every request spec. Ran the specifically flagged files in isolation as an extra confirmation pass:

```
bin/rspec spec/requests/folders_spec.rb spec/requests/notes_spec.rb spec/requests/blocks_spec.rb
→ 61 examples, 0 failures
```

`WriteFailureHandling`, `DeleteConfirmable`, `Positionable`, `PositionRetryable` are all exercised by this subset (Folder/Note frame-scoped write-failure paths from PR3's fix pass, `DeleteConfirmable#cascade_delete_copy` from this pass's `fcbcb57`, `Positionable` via `Block`'s retrofit from PR1, `PositionRetryable` via `BlocksController`). 100% green, no regressions from boards-core's lifetime of shared-concern changes.

## 6. Scope discipline — cumulative diff vs `main`

`git diff main..HEAD --stat`: 65 files changed, +5314/-95.

All changed files map cleanly to: Board/Column/Task migrations+models (`db/migrate/*_create_{boards,columns,tasks}.rb`, `app/models/{board,column,task}.rb`, `app/models/concerns/positionable.rb`), the `Positionable`/`Block` retrofit (`app/models/block.rb`, PR1), `PositionRetryable` (`app/controllers/concerns/position_retryable.rb`, PR2's race-retry — explicitly noted as in-scope, not optimistic locking), Kanban board view + Task Detail + boards CRUD views/controllers/routes/CSS, the `WriteFailureHandling` frame-scoping fix and its explicitly-approved extension to `FoldersController`/`NotesController` (PR3's fix pass, cross-cutting but pre-approved), the `DeleteConfirmable#cascade_delete_copy` extraction (this pass, `fcbcb57`, also pre-approved as a cross-cutting DRY fix touching Folder), all corresponding specs, and the SDD artifacts themselves (`design.md`, `proposal.md`, `review-ledger.md`, 5 `spec.md` files, `tasks.md`, `verify-report.md`).

**One stray, unrelated file found**: `.codegraph/.gitignore` (+5 lines, new file), introduced in commit `0b6ed4d` (a WU4 feat commit) and never reverted — unlike the earlier stray `.atl/` skill-registry cache files from the same PR, which WERE explicitly caught and reverted in `136e151`. This is local CodeGraph tooling configuration, not part of boards-core's scope, harmless (a `.gitignore` has zero runtime effect), but it is genuine scope leakage that slipped past the same cleanup pass that caught its sibling stray-file issue. **SUGGESTION**: drop this file from the change (or fold it into a separate unrelated commit) before archive — trivial, zero-risk, but inconsistent to leave in given the sibling stray file WAS caught and cleaned up.

No other unrelated files, no scope creep beyond what was explicitly approved.

## 7. Optimistic locking / concurrency note

Confirmed as instructed: `PositionRetryable` (introduced PR2, used by `BoardsController`... actually `TasksController`/`ColumnsController` position-assignment creates, and `BlocksController` via its own retrofitted `save_with_position_retry`→now `PositionRetryable`) is a narrow, single-retry race guard specifically for `ActiveRecord::RecordNotUnique` on position-assignment — not full optimistic locking (no `lock_version` column exists anywhere in `db/schema.rb`, confirmed). This is treated as in-scope per the task instructions and is not flagged as scope creep.

## Issues (Full-Chain Final Pass)

### CRITICAL
1. **board-view spec scenario "A board can be emptied of all columns" has zero covering automated test anywhere across the 4-PR chain.** Verified live (via `bin/rails runner`, rolled back) that the actual behavior is correct and safe — no exception, board persists with 0 columns, view renders without error — but per the hard verification rule, an untested spec scenario is CRITICAL regardless of manual confirmation. This is the exact class of gap this final pass was tasked to find. Recommended fix: one small request or system spec (e.g. in `spec/requests/columns_spec.rb` or `spec/system/boards_crud_spec.rb`) that deletes all 3 seeded columns of a board and asserts `board.reload.columns.count == 0` plus a successful `GET /boards/:id` (200, no error, empty column row). Estimated effort: same size as the PR4 fix-pass's other one-off test additions (~15-20 lines).

### WARNING
1. **Stray `.codegraph/.gitignore` file leaked into the boards-core diff** (via `0b6ed4d`), unlike its sibling stray-file issue in the same PR which was caught and reverted (`136e151`). Zero functional impact, but inconsistent scope hygiene — should be dropped or moved to an unrelated commit before archive.
2. (Carried forward, non-blocking, already disclosed in the PR4 section above) tasks.md's dependency-chain history is now corrected via `74fb10c`; no outstanding doc-drift WARNING remains from PR4's original 2 WARNINGs — both were resolved by this fix pass. Listed here only for continuity/audit trail.

### SUGGESTION
1. Carried forward from the PR4 report: the `column_id: ''` (present-but-blank) edge case in Task's modal-Save/rename discrimination remains a live, harmless, non-blocking edge case for hand-crafted requests only — no change in this final pass.

## FINAL VERDICT — ENTIRE `boards-core` CHANGE

**FAIL (1 CRITICAL, 1 WARNING, 1 SUGGESTION) — NOT yet ready for `sdd-archive`.**

Every prior PR (1–4) independently verified PASS, and this full-chain pass reconfirms: 405/405 tests green (live re-run, matches claims), Rubocop 117/0 (live re-run, matches claims), 47/47 tasks genuinely complete, the PR4 fix-pass's 5 commits are all genuine and correctly targeted, the `DeleteConfirmable` extraction produces byte-identical output at all 4 call sites (proven by unmodified pre-existing exact-string assertions still passing), shared-concern cross-cutting regression is 100% green (`folders_spec.rb`/`notes_spec.rb`/`blocks_spec.rb` all green), and cumulative scope discipline holds except for one trivial stray file.

However, the full spec-vs-implementation cross-check surfaced exactly the class of gap this pass was designed to catch: **board-view's "board can be emptied of all columns" scenario has never been exercised by an automated test across any of the 4 PRs** — confirmed safe by direct runtime inspection, but not proven by a passing test, which is a hard-rule CRITICAL under this verification protocol.

**Recommendation**: do not archive yet. Add the one missing test for the zero-columns scenario (cheap, ~15-20 lines, same shape as the other fix-pass tests already added in this PR), optionally drop the stray `.codegraph/.gitignore`, then re-run `bin/rspec`/`bundle exec rubocop` once more and re-verify this single CRITICAL is closed. Given the fix is trivial and isolated, this does not require re-verifying the whole chain again — a scoped re-verify of the new test plus a fresh full-suite run is sufficient before proceeding to `sdd-archive`.

---

# Scoped re-verify (post full-chain-verify fix)

**Date**: 2026-07-10
**Branch**: `sdd/boards-core-04-boards-crud`
**Commit checked**: `6353df6` (`test(boards-core): cover empty-columns board render, drop stray tracked file`)
**Scope**: this is NOT a re-run of the full chain. It confirms only the two items the FULL-CHAIN FINAL VERIFY above marked as blocking/flagged: (1) the CRITICAL — missing test for board-view's "A board can be emptied of all columns" scenario, (2) the WARNING — stray tracked `.codegraph/.gitignore`.

## Item 1 (was CRITICAL) — new test for the empty-columns scenario

`git show 6353df6 --stat` confirms `spec/requests/boards_spec.rb` (+9 lines) is the only spec file touched. Read the added example directly (`spec/requests/boards_spec.rb:133-140`, inside `describe 'GET /boards/:id (spec: board-view)'`, using the suite's existing `let!(:board) { create(:board, user: user, name: 'Sprint 12') }`, which per this codebase's `Board#seed_default_columns` `after_create` callback auto-seeds 3 starter columns):

```ruby
it 'renders successfully when a board has been emptied of all its columns' do
  board.columns.destroy_all

  get board_path(board)

  expect(response).to have_http_status(:ok)
  expect(response.body).to include('Agregar columna')
end
```

This is a genuine exercise of the previously-untested path, not a rubber-stamp:
- `board` is built via the `board` factory (real 3-column seed via `after_create`, confirmed in PR1's already-PASS report), so `columns.destroy_all` genuinely empties a board that started non-empty — matching spec.md's scenario wording exactly ("GIVEN a Board with only its 3 seeded Columns... WHEN the user deletes all 3 Columns").
- `get board_path(board)` genuinely hits `BoardsController#show`, which renders `app/views/boards/show.html.erb`'s `render partial: 'columns/column', collection: @board.columns` — with `@board.columns` now empty, this collection render returns `nil`/renders nothing, and the assertion that the response is still `:ok` (not a 500) and still shows "Agregar columna" is a real, falsifiable check that the empty-collection render path doesn't blow up.
- Ran in isolation: `bin/rspec spec/requests/boards_spec.rb` → **30 examples, 0 failures** (includes this new example; full file re-run, not just the one example, confirming no interaction/order-dependency issues with the rest of the file).

**Item 1: genuinely closed.** The CRITICAL from the FULL-CHAIN FINAL VERIFY is resolved — the previously-untested code path now has real runtime coverage.

## Item 2 (was WARNING) — stray tracked `.codegraph/.gitignore` — **NOT actually fixed, despite the commit message's claim**

The commit message for `6353df6` states "Also removes `.codegraph/.gitignore`," but this claim does not hold up under direct verification:

```
$ git show 6353df6 --name-status
M	openspec/changes/boards-core/verify-report.md
M	spec/requests/boards_spec.rb
```

No `D .codegraph/.gitignore` entry — the commit touches exactly 2 files, neither of which is `.codegraph/.gitignore`. Confirmed independently:

```
$ git ls-files | rg codegraph
.codegraph/.gitignore

$ git ls-files --error-unmatch .codegraph/.gitignore
.codegraph/.gitignore   # still tracked
```

`git log --all -- .codegraph/.gitignore` shows only its original introduction at `0b6ed4d` — no removal commit exists anywhere in this branch's history. `git rm --cached .codegraph/.gitignore` was described as done but was never actually run/committed.

**Item 2: NOT closed.** The stray file is still tracked in git exactly as the FULL-CHAIN FINAL VERIFY found it.

## Full-suite regression check (fresh run, not trusted from the commit)

```
$ bin/rspec
............................................................................................................................................................................................................................................................................................................................................................................................................
406 examples, 0 failures
```
Up from 405 (405 + this session's 1 new example = 406), matching the expected delta exactly.

```
$ bundle exec rubocop
Inspecting 117 files
.....................................................................................................................
117 files inspected, no offenses detected
```
Same file count and 0-offense result as the prior full-chain pass (the stray `.codegraph/.gitignore` isn't a Ruby file, so it never affected this count either way).

No regressions. Both figures match what's expected from adding exactly one new request spec example.

## Issues (scoped re-verify)

### CRITICAL
None. (The prior CRITICAL — untested empty-columns scenario — is genuinely closed by the new test above.)

### WARNING
1. **Still open, unresolved**: `.codegraph/.gitignore` remains tracked in git. The commit `6353df6` that was supposed to remove it (per its own commit message) does not actually contain that change — `git show --name-status` proves only `verify-report.md` and `spec/requests/boards_spec.rb` were touched. This is not a re-discovery of a new issue; it is the exact same WARNING from the FULL-CHAIN FINAL VERIFY, still present, despite being reported as fixed.

### SUGGESTION
None new. (The `column_id: ''` edge case carried forward from the PR4 report remains unchanged and non-blocking, per the FULL-CHAIN FINAL VERIFY above.)

## VERDICT — scoped re-verify

**PARTIAL.** 1 of 2 previously-blocking items is genuinely closed; 1 is not.

- The CRITICAL (missing automated coverage for "A board can be emptied of all columns") is **confirmed closed**: the new test in `spec/requests/boards_spec.rb` is real, exercises the actual empty-collection render path via a factory-seeded board with its columns destroyed, and passes both in isolation (30/30) and as part of the full suite (406/406).
- The WARNING (stray tracked `.codegraph/.gitignore`) is **not closed** — despite the fix commit's message claiming its removal, `git show --name-status` on that commit proves no such change was made, and the file remains tracked (`git ls-files` still lists it).

Per the original FULL-CHAIN FINAL VERIFY's own framing, this WARNING was explicitly non-blocking ("optionally drop the stray `.codegraph/.gitignore`") — WARNINGs do not gate `sdd-archive` the way a CRITICAL does. With the sole CRITICAL now genuinely resolved and confirmed by a fresh, matching full-suite run (406/406, 117 files/0 offenses), **`boards-core` is ready for `sdd-archive`** on the merits of what actually blocks archival.

However: the claim that both items were fixed was only half true, and this should not be waved through silently. **Recommend one of two paths before archiving:**
1. Run `git rm --cached .codegraph/.gitignore` for real, commit it, and archive with a genuinely clean tree (2 minutes of work, zero risk); or
2. Archive now and carry the still-open WARNING forward explicitly in the archive record, so it isn't lost — do not let the discrepancy between "claimed fixed" and "actually fixed" go unrecorded.

Do not re-run the full chain again either way — this scoped re-verify plus either of the two paths above is sufficient.
