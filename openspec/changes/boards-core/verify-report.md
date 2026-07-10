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
