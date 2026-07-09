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
