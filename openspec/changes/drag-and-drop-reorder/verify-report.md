# Verify Report: drag-and-drop-reorder — PR1 (Phase 1 / WU1 "reorder-infra")

**Branch**: `sdd/drag-and-drop-reorder-01-infra` (off tracker `sdd/drag-and-drop-reorder`, off `main`)
**HEAD verified**: `cbaebcc` (5 commits: `c2b091f` docs baseline is on tracker's merge-base with `main` — planning docs land on this same branch since the tracker has 0 commits of its own yet; `80a8ae7`→`cbaebcc` are the 5 WU1 commits)
**Mode**: Engram + OpenSpec file (hybrid), matching notes-core/boards-core precedent
**Verdict**: **PASS**

## Completeness (Phase 1 / WU1 — tasks.md)

All 12 tasks marked `[x]`. Verified against source, not just the checkbox:

| Task | Claim | Verified |
|---|---|---|
| 1.1–1.2 | RED/GREEN: `reposition_scope!` two-phase renumber + `FOR UPDATE` | ✅ method exists, transaction-wrapped, `scope.lock.to_a` present |
| 1.3–1.4 | Collision-avoidance under move-to-front/back/full-reverse | ✅ 3 scenarios + exact-SQL-pattern assertion in `positionable_spec.rb` |
| 1.5–1.6 | Membership guard (missing/foreign/duplicate id → `RecordNotFound`) | ✅ 3 distinct rejection tests + `Log.warn` assertion, all pre-write |
| 1.7–1.8 | Lock + idempotency | ✅ SQL-notification-based `FOR UPDATE` assertion; idempotency test |
| 1.9–1.10 | Block/Board/Column/Task append-only regression | ✅ genuine regression proof (see below), append-only `before_validation` diff is empty |
| 1.11 | Refactor, full suite green | ✅ `positionable.rb` split into `reposition_scope!` + 2 private helpers |
| 1.12 | 4 MODIFICATION delta specs | ✅ present, accurate (see below) |

No unchecked tasks. Full verification proceeds (all artifacts present: proposal, spec, design, tasks).

## Collision-Avoidance Algorithm — Line-by-Line Verification

Read `app/models/concerns/positionable.rb` in full (not sampled) plus its `git diff main`.

1. **Phase separation is genuinely non-interleaved.** `reposition_scope!` runs `validate_reposition_membership!` then `renumber_scope_in_two_phases!` sequentially in plain Ruby on one connection inside one `self.class.transaction do…end` block. `renumber_scope_in_two_phases!` issues exactly one `scope.update_all('position = -position - 1')` (phase 1, a single bulk `UPDATE`) *before* the `ordered_ids.each_with_index` loop (phase 2, N per-id `UPDATE`s) starts. This is not a design claim taken on faith — `positionable_spec.rb`'s `follows the exact two-phase pattern` test subscribes to `sql.active_record` and asserts `update_statements.size == 1 + reversed_ids.size` with the *first* statement matching `/position = -position - 1/`, proving phase 1 fully executes before any phase-2 statement is issued. **Confirmed collision-free**: phase 1's mapping `x ↦ -x-1` is injective and lands in the negative range, disjoint from all pre-existing positive positions; phase 2 only ever targets `0..n-1`, which is vacant once phase 1 completes. No naive in-place shift, no interleaving.

2. **`FOR UPDATE` lock scope.** `scope = public_send(self.class.positionable_parent).public_send(self.class.model_name.plural)` — e.g. for `Column`, `self.board.columns` (the *entire* board's column association, unfiltered by id). `scope.lock.to_a` issues `SELECT … WHERE board_id = ? FOR UPDATE`, locking every row in the sibling scope — not just the record the method was called on. The lock is acquired inside the same transaction that holds it through both renumber phases and releases only at `COMMIT`/`ROLLBACK`. Verified via the spec's SQL-notification-based `FOR UPDATE` assertion (real captured SQL, not a mocked expectation). **Confirmed**: the lock genuinely covers the full scope for the full transaction duration, correctly serializing a concurrent reorder of the same scope.

3. **Membership guard.** Read all 4 guard tests in `positionable_spec.rb`:
   - Missing sibling (`partial_ids = children.first(3)`) → `requested_ids.sort != actual_ids.sort` (different lengths) → raises, positions unchanged. ✅
   - Foreign id (`crafted_ids` swaps in another parent's child id) → set mismatch → raises; explicitly asserts the foreign child's position (`0`) is untouched too. ✅
   - Duplicate id (`duplicated_ids` repeats `children[2].id` in place of a missing sibling) → traced by hand: `Array#sort` preserves duplicates, so `[id0,id1,id2,id2].sort != [id0,id1,id2,id3].sort` (different multisets, not just different sets) → correctly raises. This is a real guard against duplicate-id smuggling, not an accidental pass — a duplicate can only produce an array of the correct length by omitting some other real id, which the multiset comparison catches. ✅
   - `Log.warn` fires with the mismatched id sets on rejection. ✅
   All 4 run *before* any write (guard call precedes `renumber_scope_in_two_phases!` in `reposition_scope!`'s transaction body) — confirmed by source order, not inferred.

4. **Attempted to break it.** Considered: (a) partial-scope reorder (moving one item without supplying the full sibling id list) — structurally impossible to smuggle through, since the guard requires the *exact* current id set (no subset accepted); the actual UI mechanism (per design.md/tasks.md WU2) always sends the full post-drop DOM order, not a delta. (b) A pre-existing non-contiguous position arrangement causing phase-2 to collide with a concurrently-inserted sibling — traced: the append-only `before_validation` always computes `maximum(:position)+1`, which combined with `reposition_scope!` always producing a contiguous `0..n-1` result guarantees the contiguity invariant holds before and after every mutation; a concurrent `INSERT` racing a reorder computes its position from the pre-transaction committed max (contiguous, so `= n`), which cannot collide with the reorder's own `0..n-1` phase-2 targets. (c) `update_all` vs. per-record `save` — confirmed both phase-1 and phase-2 statements are raw `update_all` (no callbacks, no re-triggering of the append-only `before_validation`), so caller-supplied order is never overridden mid-renumber. No collision path found. **Assessment: genuinely collision-free by construction and by test evidence, not by coincidence.**

## Regression Proof for Block/Board/Column/Task (point 5)

Read the diffs to all 4 spec files. Each adds exactly one new example, and each is a genuine regression proof, not a re-run of old assertions:

```ruby
first = described_class.create!(...)
second = described_class.create!(...)
first.reposition_scope!([second.id, first.id])   # exercises the NEW code path

third = described_class.create!(...)             # exercises the OLD append-only path
expect(third.position).to eq(2)                   # proves it still lands at max+1, no gap
```

This calls the new `reposition_scope!` method, then proves a *subsequent* append still computes `max position + 1` correctly (i.e. the reorder didn't leave stale/duplicate positions that would corrupt the append calculation). This is exactly the coexistence proof requested — both code paths are exercised in the same test, in the right order. `git diff` on the `before_validation` block itself is byte-for-byte empty (no `+`/`-` lines touch it), confirming zero production drift in the append-only path.

## `PositionRetryable` Untouched

```
$ git diff main -- app/controllers/concerns/position_retryable.rb
(no output, exit 0)
```

Confirmed empty diff — genuinely untouched.

## MODIFICATION Delta Specs (point 7)

Read all 4 delta files plus their corresponding files in `openspec/specs/` (the merged source of truth) to check accuracy:

- **notes-data-model**: `(Previously: "Blocks MUST be creatable only by appending...; no reordering mechanism is in scope for this change.")` — verified this is a verbatim match of the current `openspec/specs/notes-data-model/spec.md` requirement text. Accurate.
- **boards-data-model**: same pattern for Column and Task requirements, verbatim match confirmed. Accurate.
- **note-editor**: verbatim match confirmed. Accurate.
- **board-view**: the apply agent's judgment call is reasonable. Confirmed by reading `openspec/specs/board-view/spec.md` directly: no `### Requirement` block contains an explicit "no reordering" sentence — the only append-only framing is an implicit phrase in the file's `## Purpose` paragraph ("append-only creation affordances"), which is not itself a Requirement and thus not a valid MODIFICATION target under the delta-spec convention. Modifying the two closest, actually-affected Requirements ("Columns render left-to-right in position order", "Task cards render in position order within their column") instead, each with its own accurate `(Previously: ...)` note explaining the implicit prior framing, is a defensible and honestly-disclosed adaptation of the pattern — not a fabricated negation.

All 4 deltas correctly scope claims to "MAY be reordered" (a real, working model-layer primitive as of this PR) and cross-reference the not-yet-built UI capabilities (`block-reorder`/`column-reorder`/`task-reorder`) rather than claiming the UI itself exists. Since these deltas live only under `openspec/changes/drag-and-drop-reorder/specs/` and are explicitly deferred to merge into `openspec/specs/` at archive time (i.e. after all 4 PRs ship), there is no premature overclaim against the live spec tree.

## Runtime Evidence (executed live, not trusted from apply-progress)

```
$ bin/rspec
421 examples, 0 failures
(matches apply agent's claim: 406 baseline + 15 new = 421)

$ bundle exec rubocop
117 files inspected, no offenses detected
(matches apply agent's claim exactly)
```

## PR1 Diff Isolation (calibration check)

`git diff c2b091f cbaebcc --stat` (isolating WU1's actual code from the planning-docs baseline commit that also lives on this branch, since the tracker branch has no commits of its own yet): **482 insertions(+), 21 deletions(-) across 11 files ≈ 503 authored lines**, matching the apply-progress's stated ~503-line calibration and landing at the low end of tasks.md's forecast "500–650" band for WU1. Confirms WU1 correctly did NOT get the "cheap PR1" 1.1x discount and sits at/above the 400-line reviewer budget on its own, as flagged.

## Strict TDD Compliance

| Check | Result | Details |
|---|---|---|
| TDD Evidence reported | ✅ | Full RED/GREEN/REFACTOR table present in apply-progress |
| All tasks have tests | ✅ | 11/11 code tasks (1.12 is docs-only, correctly N/A) |
| RED confirmed (tests exist) | ✅ | All referenced test files/examples exist in `positionable_spec.rb` and the 4 model specs |
| GREEN confirmed (tests pass) | ✅ | 421/421 on live run |
| Triangulation adequate | ✅ | Membership guard: 4 distinct cases (missing/foreign/duplicate/log); collision-avoidance: 3 distinct starting orders + exact-SQL-pattern; no single-case shortcuts on multi-scenario behaviors |
| Safety Net for modified files | ✅ | `before_validation` block diff is empty; full pre-existing Block/Board/Column/Task suites run unmodified and green |

**Assertion Quality Audit**: scanned `positionable_spec.rb` and all 4 model spec additions in full. No tautologies, no assertions-without-production-calls, no ghost loops, no smoke-test-only patterns. Every new example calls `reposition_scope!` or `create!` (real production code) and asserts a specific, varying DB-read value (positions, id ordering, raised error class, unchanged position tuples) — never an empty-collection-only or type-only check. **Assertion quality: ✅ All assertions verify real behavior.**

## Issues

**CRITICAL**: None.

**WARNING**: None blocking.

**SUGGESTION**:
- SimpleCov is present in the Gemfile but wasn't explicitly invoked/reported for changed-file coverage in this verification pass (informational only — full suite passing and the exhaustive collision/guard/regression test enumeration above already give strong confidence; not a gap that changes the verdict).
- Consider (non-blocking, future polish) an explicit test proving a concurrent *append* (`PositionRetryable`'s path) during an in-flight `reposition_scope!` transaction resolves safely — the current proof is by code-path separation + untouched-file diff, which is sufficient, but a live concurrency test would make the "different concern, doesn't interact" claim executable rather than inferred.

## Final Verdict: **PASS**

WU1 "reorder-infra" is genuinely collision-free by construction, backed by real SQL-notification-based test evidence (not just green tests that happen to pass), the membership guard is airtight against foreign/missing/duplicate ids, `PositionRetryable` and the append-only path are provably untouched, the 4 regression specs are real coexistence proofs, and the 4 delta specs accurately describe the change's current and forecasted state without overclaiming UI that doesn't exist yet. Full suite (421/421) and lint (117 files, 0 offenses) both verified live.

**Next recommended**: proceed to PR2 (WU2 "block-reorder-ui") via `sdd-apply`, targeting `sdd/drag-and-drop-reorder-01-infra` per the feature-branch-chain strategy, once PR1 is merged/retargeted per the chain plan.

---

# PR1 post-fix re-verify

**Branch**: `sdd/drag-and-drop-reorder-01-infra`
**HEAD verified**: `8d31a55` (fix commits `76bf12e`, `547c2fc`, applied on top of the `cbaebcc` state verified above; `8d31a55` is this report's own prior-pass save commit)
**Trigger**: a parallel resilience review of `Positionable#reposition_scope!` (run alongside the PASS verdict above) found 2 real WARNING-severity gaps not reachable via current product code but real for any future direct caller in PR2–4. User approved fixing them before PR2 starts. This section re-verifies the fix pass independently — not by trusting the fix agent's claims.
**Verdict**: **PASS**

## Fix 1 — Deterministic `ORDER BY` on the `reposition_scope!` row lock

**Claim**: `scope.lock.to_a` → `scope.order(:position).lock.to_a`, so the `SELECT ... FOR UPDATE` lock is deterministically ordered regardless of whether the including model's `has_many` association declares `order(:position)` — closing a gap specifically reachable for `Board` (`User#has_many :boards` has no order), unlike Column/Task/Block whose parent associations already order by position.

**Verified independently, not by trusting the new spec's assertion string alone**:

1. Read `app/models/concerns/positionable.rb` — confirmed the diff is exactly `scope.lock.to_a` → `scope.order(:position).lock.to_a`, with an explanatory comment. No other line in `reposition_scope!` changed.
2. Read the new spec (`spec/models/board_spec.rb`, `'locks the sibling scope with a deterministic ORDER BY position, even though User#boards has no order'`): it subscribes to `sql.active_record`, calls `first.reposition_scope!([second.id, first.id])` on a real `Board`, and asserts a captured `SELECT "boards"` statement matches `/ORDER BY "boards"\."position".*FOR UPDATE/`.
3. **Did not stop at "the test passes."** Wrote and ran a throwaway `bin/rails runner` script against the test database (not RSpec) that opens a transaction, subscribes to `sql.active_record` directly, calls `scope.order(:position).lock.to_a` on a real `user.boards` scope with 2 boards, and prints the raw captured SQL string, then rolls back and destroys the fixtures. The **actual generated SQL** was:
   ```
   SELECT "boards".* FROM "boards" WHERE "boards"."user_id" = $1 ORDER BY "boards"."position" ASC FOR UPDATE
   ```
   This confirms `ORDER BY` genuinely precedes `FOR UPDATE` in the real Postgres query text emitted by Rails/Arel — not just that a regex happened to match a mocked or coincidentally-shaped string. Postgres accepts `ORDER BY ... FOR UPDATE` and locks/returns rows in that order, which is exactly the primitive's stated contract.
4. Verified no test-database residue was left behind by the throwaway script (users/boards matching the temp fixtures = 0 after cleanup).

**Confirmed no behavior change for Column/Task/Block**: their parent associations (`Board#has_many :columns`, `Column#has_many :tasks`, `Note#has_many :blocks`) already declare `order(:position)`, so adding an explicit `.order(:position)` to the lock query is redundant/idempotent for them — same SQL as before, since `.order(:position).lock` and the association's own declared order resolve to the same `ORDER BY` clause. The pre-existing generic lock test (`positionable_spec.rb:232`, `'acquires a row lock (SELECT ... FOR UPDATE) on the sibling scope'`, run against the `PositionableSpecChild` test double) only asserts `FOR UPDATE` presence, not its absence of `ORDER BY`, and is unaffected either way. Column/Block/Task never had their own model-specific lock-order tests before this fix (matches the original PR1 verify pass, which noted their regression specs only cover append-only coexistence, not lock SQL). Ran the full suite live (below) — all pre-existing Column/Task/Block specs pass unchanged.

**Assessment**: genuine fix, correctly scoped, proven against real generated SQL rather than trusted from the automated assertion alone. ✅

## Fix 2 — `reject_blank_reposition_ids!` guard for `nil`/blank `ordered_ids`

**Claim**: `nil`/blank `ordered_ids` now routes through the same `Log.warn` + `ActiveRecord::RecordNotFound` rejection path as the existing missing/foreign/duplicate-id cases, instead of crashing with a raw `NoMethodError` on `ordered_ids.map(&:to_i)`.

**Verified independently, not by trusting the new automated spec alone**:

1. Read `app/models/concerns/positionable.rb`: `validate_reposition_membership!` now calls `reject_blank_reposition_ids!(ordered_ids)` as its **first line**, before `requested_ids = ordered_ids.map(&:to_i).sort` — the exact line that used to raise `NoMethodError` on `nil`. Guard ordering is correct: it runs strictly before the crash point, not after.
2. `reject_blank_reposition_ids!` mirrors the existing rejection shape exactly: `return if ordered_ids.present?` (so `nil`, `[]`, and other blank values all short-circuit here, not just `nil`), then `Log.warn(...)` followed by `raise ActiveRecord::RecordNotFound, ...` — the identical pattern already used by the pre-existing mismatch guard, just extracted to its own method (needed to satisfy Rubocop `Metrics/AbcSize`/`MethodLength` on the caller).
3. **Ran the scenario myself**, not just the new spec: a throwaway `bin/rails runner` script against the test database created a real `User` → `Board` → 2 `Column`s, monkey-patched `Log.warn` to capture calls while still delegating to the original implementation, then called `col1.reposition_scope!(nil)` inside a `begin/rescue`. Live output:
   ```
   OK: raised ActiveRecord::RecordNotFound -- Column reposition ordered_ids is missing or blank
   Log.warn calls captured: 1
     warn(["reposition_scope! rejected: ordered_ids is missing or blank"], {model: "Column", requested_ids: nil})
   ```
   Confirms genuinely `ActiveRecord::RecordNotFound` (not `NoMethodError`), and exactly one `Log.warn` call with the expected message and `model:`/`requested_ids:` payload — matching the same warning shape already proven for the missing/foreign/duplicate-id cases in the original PR1 pass. Fixtures cleaned up after (users/boards/columns matching the temp fixtures = 0 after cleanup, confirmed by a follow-up count query).
4. Read the 2 new specs in `spec/models/concerns/positionable_spec.rb` (`'raises RecordNotFound (not a raw NoMethodError) when ordered_ids is nil, leaving ALL positions unchanged'`, `'logs a warning when rejecting a nil ordered_ids'`): both call the real `reposition_scope!(nil)` on `PositionableSpecChild` and assert against real captured state/mock calls — not tautological.

**Assessment**: genuine fix, guard ordering is correct (runs before the crash point), independently reproduced live against the real database rather than trusted from the spec alone. ✅

## Scope Discipline

```
$ git diff --stat cbaebcc..547c2fc
 app/models/concerns/positionable.rb       | 17 ++++++++++++++++-
 spec/models/board_spec.rb                 | 23 +++++++++++++++++++++++
 spec/models/concerns/positionable_spec.rb | 24 ++++++++++++++++++++++++
 3 files changed, 63 insertions(+), 1 deletion(-)
```

Only 3 files touched across both fix commits, all narrow and additive:

- `renumber_scope_in_two_phases!` (the two-phase collision-free renumber algorithm) does **not appear in either diff hunk at all** — byte-for-byte unchanged.
- The pre-existing membership-mismatch comparison block (`requested_ids = ordered_ids.map(&:to_i).sort` ... `raise ActiveRecord::RecordNotFound, "... does not match its sibling scope"`) is **unchanged**; only one new line (`reject_blank_reposition_ids!(ordered_ids)`) was inserted immediately before it.
- `app/controllers/concerns/position_retryable.rb`: confirmed empty diff against both `main` and `cbaebcc` (`git diff cbaebcc..547c2fc -- app/controllers/concerns/position_retryable.rb` and `git diff main -- app/controllers/concerns/position_retryable.rb` both produced zero output) — genuinely untouched.

**Confirmed: neither fix touched the core two-phase renumber algorithm or the pre-existing membership-mismatch rejection logic that already passed exhaustive review in the first verify pass.**

## Runtime Evidence (executed live)

```
$ bin/rspec
424 examples, 0 failures
(matches apply-progress's claim: 421 baseline + 3 new = 424)

$ bundle exec rubocop
117 files inspected, no offenses detected
(matches apply-progress's claim exactly)
```

Note on methodology: the first live `bin/rspec` run in this pass showed 1 unrelated failure (`user_spec.rb`, `User.count` expected 2 got 3) caused by a stray `User` record left in the test database by this verifier's own first throwaway `bin/rails runner` script (which used `User.first || User.create!` and the test DB had no `User` at that point). This was verifier tooling contamination, not a defect in either fix — it was identified, the residual record was deleted, and the suite was re-run clean (424/424) before drawing any conclusion. All subsequent throwaway scripts in this pass explicitly created and destroyed their own fixtures and were confirmed to leave zero residue.

## Issues

**CRITICAL**: None.

**WARNING**: None — both previously-flagged resilience gaps are genuinely closed, correctly scoped, and independently reproduced against live behavior (not just trusted from claims or from the new specs' assertion strings).

**SUGGESTION**: None new. The 2 non-blocking suggestions from the original PR1 pass (SimpleCov changed-file coverage not explicitly invoked; a live concurrent-append-during-reorder test would be nice-to-have) still stand as future polish and remain non-blocking.

## Final Verdict for PR1 as a whole: **PASS**

PR1 ("reorder-infra") passed its original exhaustive verification pass (0 CRITICAL, 0 blocking WARNING) and has now also closed both WARNING-severity resilience gaps found by the parallel review, with each fix independently re-verified against real generated SQL and real live runtime behavior — not merely trusted from the fix agent's or the new specs' claims. Scope stayed narrow and additive: the core two-phase renumber algorithm and the pre-existing membership-mismatch logic are untouched, and `PositionRetryable` remains untouched. Full suite (424/424) and lint (117 files, 0 offenses) both verified live in this pass.

**Next recommended**: proceed to PR2 (WU2 "block-reorder-ui") via `sdd-apply`, targeting `sdd/drag-and-drop-reorder-01-infra` per the feature-branch-chain strategy. `Positionable#reposition_scope!`'s safety contract now holds unconditionally for any caller, including the direct calls PR2–4 will add.

---

# Verify Report: drag-and-drop-reorder — PR2 (Phase 2 / WU2 "block-reorder UI")

**Branch**: `sdd/drag-and-drop-reorder-02-block-ui` (off PR1 tip `3d818d8`, verified PASS, off tracker `sdd/drag-and-drop-reorder`, off `main`)
**HEAD verified**: `aef6541` (7 commits: `abe0b52`→`aef6541`)
**Mode**: Engram + OpenSpec file (hybrid)
**Verdict**: **PASS WITH WARNINGS** (1 CRITICAL, 0 blocking WARNING beyond the CRITICAL, 1 SUGGESTION)

PR1 was already independently verified PASS (0 CRITICAL/0 WARNING after its resilience fix pass); this pass spot-checks PR1-owned code only for regressions (full suite still 430/430, `Positionable#reposition_scope!`/`PositionRetryable` diffs against PR1 tip are empty outside `blocks_controller.rb`'s new call site) and focuses on PR2's own 11 tasks and the 3 flagged self-reported items.

## Completeness (Phase 2 / WU2 — tasks.md, 11 tasks)

All 11 tasks marked `[x]`. Verified against source, not just the checkbox:

| Task | Claim | Verified |
|---|---|---|
| 2.1 | RED: `PATCH /notes/:note_id/blocks/reorder` renumbers all 5 types | ✅ `spec/requests/blocks_spec.rb:168-177` — reversed-order 5-type example, real assertions on `Block.find(id).position` |
| 2.2 | GREEN: route + `blocks#reorder` scoped via `current_user.notes.find(note_id).blocks` | ✅ `set_note` (`current_user.notes.find(params.expect(:note_id))`) + `@note.blocks.first&.reposition_scope!(params[:ids])`, `head :ok` |
| 2.3 | RED: cross-user 404 + membership-guard failure, never redirects | ✅ 3 examples (`blocks_spec.rb:184-206`) — see dedicated analysis below; confirmed genuine, not vacuous |
| 2.4 | GREEN: confirm `WriteFailureHandling`-consistent response, no `redirect_to` | ✅ confirmed — see "Item 3" analysis below |
| 2.5 | GREEN: `pin "sortablejs"` | ✅ `config/importmap.rb`, vendored `vendor/javascript/sortablejs.js` @1.15.7 |
| 2.6 | RED: system spec, drag fires PATCH, persists on reload | ✅ `spec/system/note_editor_reorder_spec.rb:26-34` |
| 2.7 | GREEN: `sortable_controller.js`, capture pre-drag order, PATCH on `onEnd`, revert+banner on non-2xx | ✅ present; revert logic independently traced — see "Item 1"/revert analysis below |
| 2.8 | GREEN: mount on note-editor blocks list, handle on shared row wrapper | ✅ `notes/_editor.html.erb` + `blocks/_row.html.erb` |
| 2.9 | RED: stubbed failure reverts DOM + shows banner | ✅ `note_editor_reorder_spec.rb:36-45` — asserts final DOM order equals **pre-drag** order, not just banner visibility |
| 2.10 | GREEN: confirm revert-on-failure path | ✅ same example, passing |
| 2.11 | REFACTOR: zero block-type branching, full WU2 suite green | ✅ `rg block_type app/javascript/controllers/sortable_controller.js` → 0 matches; WU2 slice 24/24 (`bin/rspec spec/requests/blocks_spec.rb spec/system/note_editor_reorder_spec.rb`) |

No unchecked tasks. Full verification proceeds (all artifacts present: proposal, specs, design, tasks).

## Spec Compliance Matrix

**`block-reorder` spec** (5 requirements, 6 scenarios):

| Requirement/Scenario | Status | Evidence |
|---|---|---|
| Blocks are drag-reorderable within their note (2 scenarios) | ✅ COMPLIANT | `note_editor_reorder_spec.rb` real Selenium drag; `blocks_spec.rb` 5-type request-level renumber; `_row.html.erb` wraps all 5 types uniformly |
| Reorder shifts sibling positions contiguously (2 scenarios) | ✅ COMPLIANT | inherited from PR1's `reposition_scope!` two-phase renumber (already verified PASS), re-exercised here via the reversed-order request spec |
| Block reorder is scoped to its own note (1 scenario) | ✅ COMPLIANT | `set_note` scopes via `current_user.notes.find`; cross-note reorder is a subset of the cross-user 404 test (foreign note → 404, no position change) |
| Block drag reorder is desktop pointer-only for this change (1 scenario) | ✅ COMPLIANT | real desktop mouse drag via Selenium `ActionBuilder`; `forceFallback: true` does not change this — see Item 1 analysis |
| No keyboard reorder alternative for blocks | ✅ COMPLIANT (by omission, as spec requires) | no keyboard handler added anywhere in `sortable_controller.js` or the views |

**`reorder-persistence` spec** (4 requirements, 5 scenarios, scoped to block-reorder's slice of it):

| Requirement/Scenario | Status | Evidence |
|---|---|---|
| A drop persists via a server request | ✅ COMPLIANT | `persist()` fires `fetch(PATCH)` on `onEnd` |
| Reorder is atomic across the affected sibling scope (2 scenarios) | ✅ COMPLIANT | inherited from PR1, re-exercised at the controller boundary (missing-siblings/foreign-id tests assert positions unchanged after a rejected reorder) |
| The UI reflects confirmed order or reverts on failure (2 scenarios) | ✅ COMPLIANT | independently traced — see revert analysis below; confirmed genuine DOM restoration, not merely an error message left over the wrong optimistic state |
| A failed reorder gives visible user feedback, never silent | ✅ COMPLIANT | `revert()` always pairs `applyOrder(preDragOrder)` with `showError()`; system spec asserts both the banner AND the restored order in the same example |

## Item 1 — `forceFallback: true` (self-reported, not in tasks.md)

**Assessment: reasonable, low-risk, correctly scoped.**

- SortableJS's native HTML5 DnD mode is well known to be unreliable under Selenium WebDriver's synthetic event model — this is a legitimate, widely-documented testability tradeoff, not a shortcut.
- Read the vendored `vendor/javascript/sortablejs.js` default options directly: `forceFallback:false` by default, and setting it `true` only changes `this.nativeDraggable = !e.forceFallback && Gt` — i.e. it switches the drag-tracking mechanism (native `dragstart`/`dragover` events vs. `mousedown`/`mousemove`/`mouseup` simulation) but does not alter any of the drop-target computation, ordering logic, or event payload (`onStart`/`onEnd`) the controller depends on. Functionally equivalent from `sortable_controller.js`'s point of view.
- **Touch/accessibility concern raised in the task, addressed**: `forceFallback` mode does respond to touch events too (SortableJS's fallback listens to `mousedown`/`touchstart` both), which could in theory make touch dragging *more* functional than native HTML5 DnD (native HTML5 DnD generally does not fire on touch at all). This does not violate the `block-reorder` spec: the spec states touch/mobile is "NOT a tested or guaranteed behavior of this change," not "MUST NOT work" — design.md's own open question anticipated exactly this ("Touch/mobile drag scoped out of *tested* support (SortableJS may work, unverified)"). No spec conflict.
- Documented inline in the controller with a clear rationale comment. Verdict: acceptable, no change needed.

## Item 2 — Newly-created block lacks `.block-row` wrapper until reload

**Assessment: CRITICAL — worse in scope than the self-report describes. Real user-facing regression, should be fixed before this PR is considered done.**

The apply agent flagged this as "the new block itself won't be draggable until reload." Verified this claim and found the actual blast radius is broader: it breaks reordering of **every** block in the note (not just the new one) until the page reloads.

Traced the mechanism directly:

1. `BlocksController#create` renders `turbo_stream.append('note-editor-blocks', partial: "blocks/#{@block.block_type}/show", ...)`. The `show` partial (e.g. `blocks/paragraph/_show.html.erb`) self-wraps in `turbo_frame_tag(block, class: "block-frame")` — a bare `<turbo-frame id="block_N">`, with **no `.block-row` wrapper and no `data-id` attribute**.
2. `#note-editor-blocks` (the div with `id="note-editor-blocks"`) is *also* `sortable_controller.js`'s `list` target (`data-sortable-target="list"`, per `notes/_editor.html.erb`). `turbo_stream.append` targets that exact element, so the new `<turbo-frame>` becomes a **direct child of the sortable list**, sitting alongside the `.block-row` divs.
3. Read `vendor/javascript/sortablejs.js`'s default options: for a non-`<ul>/<ol>` list, `draggable` defaults to `>*` — **every direct child is treated as a sortable item**, regardless of markup shape. There is no `filter`/`draggable` selector configured in `sortable_controller.js` to exclude non-`.block-row` children.
4. `sortable_controller.js#currentIds()` does `Array.from(this.listTarget.children).map((row) => row.dataset.id)`. For the new `<turbo-frame>` child, `dataset.id` is `undefined` (no `data-id` attribute present).
5. This method is called by `persist()` on **every** `onEnd` — i.e. every time *any* block in the note is dragged, not just the new one. `buildBody()` then does `body.append("ids[]", id)` for each entry, and `FormData` coerces `undefined` to the literal string `"undefined"`.
6. Server-side, `reposition_scope!(params[:ids])` receives an `ids` array containing `"undefined"`. `"undefined".to_i` is `0`, which will not match any real sibling id, so `validate_reposition_membership!`'s set-equality check fails and it raises `ActiveRecord::RecordNotFound` — a 404.

**Net effect**: after a user creates any new block in a note (via the "+ Agregar bloque" affordance) and does *not* reload, **every subsequent drag-reorder attempt on that note — of any block, old or new — fails** and triggers the revert-and-banner path, until the page is reloaded. This is not a cosmetic gap; it silently disables the entire feature this PR ships, for the single most natural real-world sequence: create a block, then reorder.

**Mitigating factor**: the failure is *safe*, not silent — it correctly routes through the already-verified revert-on-failure path (DOM reverts, banner shows, no data corruption, no spec scenario technically violated since "gives visible feedback, never silent" and "atomicity" both hold). This is a false-failure/broken-feature bug, not a data-integrity or silent-failure bug. That is why it does not also break the `reorder-persistence` spec's own scenarios on paper — but it makes the *entire block-reorder feature functionally unusable* after the most common real-world action sequence, which is a CRITICAL-level regression against the intent of this PR, not merely a UX polish item.

**Recommendation**: fix before merge — render `blocks/row` (not the raw type partial) from `BlocksController#create`'s `turbo_stream.append`, mirroring how the note-editor's initial render already does it. This is a small, scoped fix (one line in `blocks_controller.rb#create`), well within this PR's existing footprint, and directly restores the value proposition of the PR for the create→reorder sequence.

## Item 3 — Task 2.3's RED test "didn't actually fail"

**Assessment: claim is genuinely true, not a Strict TDD violation.**

Read `spec/requests/blocks_spec.rb:179-206` (the 3 cross-user/membership-guard examples) and traced both failure paths to their actual production code:

- **Cross-user 404** (`patch reorder_note_blocks_path(other_note), ...`): `set_note` calls `current_user.notes.find(params.expect(:note_id))`. For another user's note, this is a real `ActiveRecord::RecordNotFound` from Rails' own scoped-association `find` — **if `current_user.notes.find` were changed to unscoped `Note.find` (removing the "for free" protection), this test would genuinely fail**: the note would be found, `reorder` would proceed, and the response would be `200 :ok`, not `404`. Confirmed non-vacuous by tracing what would happen if the guard were removed.
- **Missing-siblings / foreign-id guard failures**: both route through `reposition_scope!`'s `validate_reposition_membership!` (PR1, already verified). **If PR1's guard were absent** (hypothetically, `reposition_scope!` just renumbered whatever `ordered_ids` it was given), the missing-siblings test would get a `200` and the position-unchanged assertion (`expect([...].map(&:position)).to eq([0,1,2,3,4])`) would fail because the renumber would have proceeded on a partial set, and the foreign-id test's `not_to be_successful` would also fail (a `200` is "successful"). Both are real, falsifiable assertions, not tautologies.
- `ApplicationController#render_not_found` (`rescue_from ActiveRecord::RecordNotFound, with: :render_not_found`) does `render file: Rails.public_path.join('404.html'), status: :not_found, layout: false` — genuinely non-redirecting (`render`, not `redirect_to`). Confirmed by direct source read, not inferred.
- **`WriteFailureHandling`** (read `app/controllers/concerns/write_failure_handling.rb` in full): it is scoped to `RecordInvalid`/`RecordNotDestroyed`/`StatementInvalid`, not `RecordNotFound` — `BlocksController` does not (and should not) include it. The global `ApplicationController` 404 rescue independently satisfies the same "never redirect on failure" contract the concern was built to protect elsewhere. The apply agent's claim that no new rescue code was needed is accurate.

Marking task 2.3 as a "confirm" (RED written, genuinely evaluated as already-passing due to pre-existing protections, documented honestly) rather than fabricating an artificial failure is the correct call and consistent with WU1's own precedent (1.4/1.8/1.10 in PR1, already accepted). **Not a Strict TDD violation** — the RED attempt was genuine and its outcome (immediate pass) was reported truthfully rather than staged.

## Runtime Evidence (executed live)

```
$ bin/rspec
430 examples, 0 failures
(matches apply agent's claim exactly)

$ bundle exec rubocop
118 files inspected, no offenses detected
(matches apply agent's claim exactly)
```

## Diff Size vs. Forecast

`git diff 3d818d8..aef6541 --stat` (excluding vendored `sortablejs.js`): **332 insertions(+), 22 deletions(-) across 11 files = 354 authored lines** — matches apply-progress's claim exactly, comfortably under the 400-line review budget.

## Strict TDD Compliance

| Check | Result | Details |
|---|---|---|
| TDD Evidence reported | ✅ | Full RED/GREEN/TRIANGULATE/REFACTOR table present in apply-progress |
| All tasks have tests | ✅ | 2.5 (importmap pin) correctly N/A — purely structural, one possible output |
| RED confirmed (tests exist, genuinely evaluated) | ✅ | 2.1/2.6/2.9 genuine RED (`NoMethodError`/`Capybara::ElementNotFound`); 2.3's non-failing RED independently confirmed genuine (see Item 3) |
| GREEN confirmed (tests pass) | ✅ | 430/430 on live run |
| Triangulation adequate | ✅ | 2.3: 3 distinct guard-failure cases; 2.6/2.9: success + failure system-spec pair with real Selenium drag |
| Assertion quality | ✅ | scanned `blocks_spec.rb`'s reorder block and `note_editor_reorder_spec.rb` in full — no tautologies; failure-case system spec asserts the actual restored DOM order (`[first_block.id, second_block.id]`), not just banner presence |

## Issues

**CRITICAL**:
- **Item 2** — `BlocksController#create`'s `turbo_stream.append` renders the raw per-type partial instead of `blocks/_row`, so a newly-created block joins the sortable list without a `data-id` attribute. This breaks `currentIds()`/`buildBody()` for **every** subsequent drag in that note (not just the new block), causing every reorder attempt to be rejected server-side (safely, via the existing revert-on-failure path, so no data corruption — but the entire block-reorder feature this PR ships becomes unusable) until the page reloads. Real, easily-reachable via the most natural usage sequence (create a block, then reorder). Recommend fixing before merge: render `blocks/row` from `#create`'s `turbo_stream.append`.

**WARNING**: None beyond the CRITICAL above.

**SUGGESTION**:
- Consider adding a regression test (request or system spec) for "create a block, then reorder the note" once Item 2 is fixed, so this exact failure mode has a permanent regression guard — none of PR2's current specs create-then-reorder in the same example.

## Final Verdict: **PASS WITH WARNINGS** (1 CRITICAL open)

All 11 Phase 2 tasks are genuinely complete and match their source; both spec files (`block-reorder`, `reorder-persistence`) are behaviorally compliant per real, non-vacuous test evidence; the revert-on-failure DOM logic was independently traced and confirmed to genuinely restore pre-drag order (not merely display an error over a stale optimistic state); `forceFallback: true` and task 2.3's non-failing RED are both confirmed as honest, low-risk, spec-compliant deviations. Full suite (430/430) and lint (118 files, 0 offenses) verified live. However, independent tracing of the self-reported "known UX gap" (Item 2) found it to be broader and more severe than described — it disables block-reorder for the entire note, not just the new block, immediately after the most common real-world usage sequence — which is a CRITICAL functional regression against this PR's core purpose, not an acceptable-to-defer polish item.

**Next recommended**: `sdd-apply` — fix Item 2 (`blocks_controller.rb#create` → render `blocks/row`) as a small scoped follow-up commit on this same branch before merging/chaining PR3 (WU3 column-reorder-ui) or PR4 (WU4 task-reorder-ui) off this tip. Re-run `sdd-verify` on the fix before archiving.

## PR2 post-fix re-verify

Re-verification of PR2 (Phase 2 / WU2 "block-reorder UI") on branch `sdd/drag-and-drop-reorder-02-block-ui` after a targeted fix pass addressing the single CRITICAL and related WARNING found by the prior verify pass + an independent parallel resilience review (both found the same root-cause bug). HEAD at re-verify time: `12c2261` (2 new fix commits `3220da8`, `57f4e70` on top of the prior PR2 tip `aef6541`, plus a docs commit recording the original verify report).

## Fix 1 — `BlocksController#create` renders `blocks/row` instead of the raw per-type partial

Read `app/views/blocks/_row.html.erb`'s locals contract directly: it expects a single local `block:` and renders `.block-row` + `data-id="<%= block.id %>"` + `.block-row__handle` + `render "blocks/#{block.block_type}/show", block: block` inside. `BlocksController#create`'s new `turbo_stream.append('note-editor-blocks', partial: 'blocks/row', locals: { block: @block })` passes exactly that local — this is the SAME call signature `app/views/notes/_editor.html.erb` already uses for every pre-existing block (`render 'blocks/row', block: block`), not a guessed or invented contract. No mismatch risk, no template-error risk — confirmed genuine, not a superficial partial-name swap.

Traced the new system spec (`'a block created via the picker is immediately draggable and does not break reordering the rest of the note'`, `spec/system/note_editor_reorder_spec.rb`): it visits the note, opens the picker (`.add-block__trigger` → `click_button 'Párrafo'`), waits for `.block-row` count to reach 3 (avoiding the async-create race noted in apply-progress), reads the new block's id from the DB, asserts it has `.block-row[data-id]` + `.block-row__handle`, then immediately (same session, no reload) drags two of the pre-existing blocks and asserts the reorder succeeds and survives a reload. This is the EXACT sequence the original bug required to manifest (create → immediately drag, no intervening reload) — genuinely non-vacuous. Confirmed it would fail against the pre-fix code: with the raw per-type partial, the new child has no `data-id`, so `currentIds()` includes `undefined` in the dragged blocks' PATCH `ids[]`, `reposition_scope!`'s membership guard rejects the whole set with `ActiveRecord::RecordNotFound`, the request 404s, `revert()` fires, and the post-drag DOM order assertion (`[second_block.id, first_block.id, new_block.id]`) would not match the reverted (pre-drag) order — a real, falsifiable RED.

Checked the existing (pre-seeded-via-factory) create/reorder specs for breakage risk: `spec/requests/blocks_spec.rb`'s 5 `%w[paragraph heading checklist bulleted_list table]` create-and-turbo_stream specs only assert `response.media_type`, `'turbo-stream'`, `action="append"`, and `target="note-editor-blocks"` — all of these are emitted by the `turbo_stream.append` helper itself regardless of which partial is rendered inside it, so the partial swap cannot break them (confirmed no test in that file asserts on the raw partial's specific markup). The two pre-existing system specs (drag success, drag-and-revert-on-failure) both pre-seed blocks via `create(:block, ...)` factories, never call `POST .../blocks`, so they don't exercise `#create`'s render path at all and are structurally unaffected. Full suite run (below) confirms zero regressions.

## Fix 2 — `sortable_controller.js#persist()` in-flight guard

Read `persist()` directly (`app/javascript/controllers/sortable_controller.js:52-71`): `this.sortable.option("disabled", true)` is the first statement inside the `async` function body, executed synchronously (JS semantics: code before an async function's first `await` runs synchronously on the calling turn) — so the guard is active before the `fetch()` call is even issued, not after some async delay. The `fetch`/`if (!response.ok) this.revert()` logic is now wrapped in a `try`, and `this.sortable.option("disabled", false)` sits in a `finally` block, so re-enabling happens on both the success path (`response.ok`) and the failure path (non-2xx → `revert()` still runs inside `try`, then `finally` re-enables) — confirmed NOT a success-path-only guard, and confirmed it cannot get stuck disabled forever, since `finally` runs even if `revert()` itself threw (it does not, but the structural guarantee holds regardless).

Traced the new system spec (`'blocks starting a second drag while a reorder request is still in flight, and re-enables it once settled'`): stubs `BlocksController#reorder` with `and_wrap_original` + `sleep 0.6` to hold the request open server-side, performs a first real drag (optimistic DOM move fires, `persist()` starts and disables the sortable), attempts a second real drag during the 0.6s window, and asserts both that the DOM did not move again AND that `call_count` stayed at `1` — this is a meaningful assertion of the disabled state actually blocking SortableJS's own drag-start detection (not just "the second request never got a chance to run" — if the guard were missing, the second `drag_block` would fire a real second PATCH and move the DOM again, both of which the assertions would catch). After `sleep 1` (past the 0.6s response delay), it re-confirms `call_count == 1` and the DOM is still settled, then performs a third real drag and asserts it succeeds — proving re-enablement genuinely happened, not just that disabling worked. Not a trivial/tautological test.

## Scope Discipline

`git diff aef6541..57f4e70 --stat` (both fix commits combined, from the pre-fix PR2 tip) touches exactly 3 files: `app/controllers/blocks_controller.rb` (+10/-1), `app/javascript/controllers/sortable_controller.js` (+35/-11 including comments), `spec/system/note_editor_reorder_spec.rb` (+68 across both commits' new specs). Confirmed via `rg` that `app/models/concerns/positionable.rb` and `app/controllers/concerns/position_retryable.rb` do not appear in either commit's diff — `reposition_scope!` references inside `blocks_controller.rb` are pre-existing call sites/comments in the untouched `#reorder` action and in fix 1's new inline comment explaining the bug, not new logic. This is a narrow, additive UI-layer fix as scoped — the PR1 primitive is untouched.

## Runtime Evidence (executed live)

```
$ bin/rspec
432 examples, 0 failures
Finished in 40.4 seconds

$ bundle exec rubocop
Inspecting 118 files
......................................................................................................................
118 files inspected, no offenses detected
```

Both match the fix agent's claims exactly (432/432, up from the pre-fix baseline of 430/430; 118 files/0 offenses).

## Issues

**CRITICAL**: None.

**WARNING**: None.

**SUGGESTION**:
- None new. The prior report's suggestion (add a create-then-reorder regression test) is now satisfied by fix 1's new system spec.

## Final Verdict for PR2 as a whole: **PASS**

Both fixes are genuine, correct, and narrowly scoped. Fix 1's `blocks/row` locals contract matches exactly what `notes/_editor.html.erb` already uses — no invented contract, no template-error risk — and its regression spec exercises the precise create-then-immediately-drag-no-reload sequence that caused the original bug, confirmed as a real RED against pre-fix code without actually reverting the code to check. Fix 2's `finally`-based re-enable covers both the success and failure paths and is synchronously active before the fetch is issued, closing the race window described in the resilience review; its spec meaningfully asserts the disabled state blocks a real second drag attempt, not just that a duplicate request didn't matter. Neither fix touched `Positionable#reposition_scope!`, `PositionRetryable`, or any other PR1 shared-infra file. Full suite 432/432 and rubocop 118/0 both re-run live and match claims.

**Next recommended**: Proceed to PR3 (WU3 column-reorder-ui) off this branch tip (`12c2261` after this report is recorded). This PR2 branch is now clean and ready to archive/merge.

**Carried-forward flag for the PR3 apply agent**: `sortable_controller.js` is reused unmodified by WU3 and WU4, so fix 2 (the in-flight guard) automatically carries over safely. Fix 1's root cause does NOT automatically carry over — it was a `BlocksController#create`-specific bug (a `turbo_stream.append` rendering a raw/unwrapped partial into the same element `sortable_controller.js` mounts as its `list` target), not a `sortable_controller.js` bug. `ColumnsController#create` (WU3) must be checked for the identical raw-partial-vs-wrapped-row pattern before assuming reuse of the JS controller makes column creation safe — if `ColumnsController#create`'s `turbo_stream.append` renders a raw column partial instead of whatever shared wrapper WU3 defines for its sortable column rows, it will reproduce this exact bug class for columns.

## PR3 verify (WU3 column-reorder-ui)

Verification of PR3 (Phase 3 / WU3 "column-reorder UI") on branch `sdd/drag-and-drop-reorder-03-column-ui`, branched off PR2's verified-PASS tip `675d46d` (tracker `sdd/drag-and-drop-reorder`, off `main`). HEAD confirmed via `git log`: `fe45b87` (4 commits: `eee04f7` RED, `8085621` GREEN endpoint+mount, `e2aab49` system spec, `fe45b87` tasks-complete docs commit) — matches the apply agent's report exactly.

### Tasks 3.1–3.7 — genuinely complete

All 7 Phase 3 checkboxes in `tasks.md` are marked `[x]` and independently confirmed against the diff:

- **3.1/3.2** — `spec/requests/columns_spec.rb` gained the `PATCH /boards/:board_id/columns/reorder` describe block; `config/routes.rb` adds `collection { patch :reorder }` nested under `resources :boards → resources :columns, only: [:create], shallow: true`; `ColumnsController#reorder` reads exactly `@board.columns.first&.reposition_scope!(params[:ids])` then `head :ok`, with `set_board` (`before_action :set_board, only: %i[create reorder]`) scoping via `current_user.boards.find(params.expect(:board_id))` — correct cross-user scoping, mirrors `BlocksController#reorder` exactly as claimed.
- **3.3/3.4** — cross-user 404 and membership-guard non-2xx/non-redirect both covered by real request-spec examples (`spec/requests/columns_spec.rb:280-300`); `ActiveRecord::RecordNotFound` from `reposition_scope!`'s guard is caught by `ApplicationController`'s existing `rescue_from ActiveRecord::RecordNotFound, with: :render_not_found` (line 29) — no new rescue needed, consistent with 2.4's precedent.
- **3.5** — `spec/system/board_view_reorder_spec.rb` has 3 real Capybara/Selenium examples: successful drag+reload-persistence, stubbed-failure revert+banner, and the create-then-drag regression (see below). All 3 use the same `forceFallback`-compatible pointer `action` sequence established in WU2's `note_editor_reorder_spec.rb`.
- **3.6** — `sortable_controller.js` is mounted unmodified on `boards/show.html.erb` (`data-controller="sortable"`, `data-sortable-target="list"` on the new `board-view__columns-list` wrapper, `.block-row__handle` reused verbatim on `columns/_column.html.erb` as the drag handle, `data-id="<%= column.id %>"` added).
- **3.7** — confirmed live: `git diff --stat 675d46d..fe45b87 -- app/javascript/controllers/` is empty (zero output, exit 0). Full diff-stat between the two tips touches exactly 8 files, none under `app/javascript/`: `board_view.css`, `columns_controller.rb`, `boards/show.html.erb`, `columns/_column.html.erb`, `routes.rb`, `tasks.md`, `columns_spec.rb`, `board_view_reorder_spec.rb`. Task 3.7's "zero new JS" claim is genuine.

### Spec compliance — `column-reorder` and `reorder-persistence`

Both spec files' requirements map to real, non-vacuous coverage:

- "Columns are drag-reorderable" / "shifts sibling positions contiguously" — request spec's reversed-order example (`[done, in_progress, todo]` → positions `[0,1,2]`) and system spec's real drag both exercise this against `Positionable#reposition_scope!` (unchanged since PR1, already verified).
- "Column reorder is scoped to its own board" — cross-board 404 request-spec example, and `set_board` scoping the lookup through `current_user.boards` before any column is touched.
- "Desktop pointer-only" — `forceFallback: true` inherited unmodified from WU2, already verified as a correct, honest deviation (not touched this PR).
- "No keyboard reorder alternative" — confirmed by absence: no `keydown`/ARIA reorder handler anywhere in `columns/_column.html.erb` or `sortable_controller.js`.
- `reorder-persistence`'s atomicity/revert/visible-feedback requirements are inherited unmodified from WU2's shared `sortable_controller.js` (`persist()`/`revert()`/`showError()`), reused verbatim here — no new logic to re-verify, confirmed by the empty JS diff (3.7).

### Deep-dive: the "+ Agregar columna" / `data-id` fix (verified rigorously)

**1. Was the bug real pre-PR3?** Read `675d46d:app/views/boards/show.html.erb` directly: pre-PR3, `board-view__columns` was a *flat* `display: flex` div containing the rendered Column partials directly followed by `boards/_add_column`'s `#add-column-affordance` sibling — and, critically, **no `data-controller="sortable"` existed anywhere in the pre-PR3 view at all** (WU3 is the first PR to mount it on columns). So the "bug" is not a pre-existing runtime bug in production — it's a bug that the *naive, most-obvious* implementation of WU3 would have shipped: had the apply agent simply added `data-controller="sortable"` / `data-sortable-target="list"` directly onto the existing flat `board-view__columns` div (the shortest-path implementation, since that div already held both the columns AND the affordance as direct children), `sortable_controller.js#currentIds()`'s `Array.from(this.listTarget.children).map(row => row.dataset.id)` would have included the affordance's `undefined` `dataset.id` on every single drag, breaking `reposition_scope!`'s membership guard for the whole row unconditionally. Confirmed via `git show 675d46d:app/views/boards/_add_column.html.erb`: the affordance genuinely had no `data-id` attribute pre-PR3 (and still has none post-PR3 — it isn't meant to). This is the same failure class WU2 actually shipped and had to fix post-hoc (block-create); WU3's apply agent avoided shipping it in the first place rather than fixing it after the fact — a legitimate, verifiable claim, correctly caveated as "what became" rather than overclaiming a literal pre-PR3 production bug.
**2. Is the fix genuine?** `git diff 675d46d..fe45b87` confirms `board-view__columns-list` (`data-sortable-target="list"`) is a new wrapper div containing ONLY the rendered `columns/column` partials; `boards/_add_column` renders as the next flex sibling of that wrapper, outside it, exactly as documented. `board_view.css` adds `.board-view__columns-list { display: contents; }` with a comment explaining the box-tree removal. This is a real, correct, standard CSS technique — `display: contents` causes an element to generate no box of its own, promoting its children to be direct children of their grandparent's formatting context (here, direct flex items of `.board-view__columns`, which retains `display: flex; gap: 24px; align-items: flex-start`) — independently confirmed correct, not merely asserted. `currentIds()` only reads `this.listTarget.children` (direct children), so with the affordance now a sibling of `listTarget` rather than a child, it is structurally excluded from every drag's `ids[]` — verified by reading `sortable_controller.js` directly, unmodified since WU2.
**3. Is there a real regression test?** Yes, and it is non-trivial: `board_view_reorder_spec.rb`'s very first example (`'dragging a column via its handle fires the reorder PATCH...'`) calls `visit board_path(board)` — which always renders the "+ Agregar columna" affordance in the DOM — then immediately drags a real column via Capybara/Selenium. This is exactly the scenario that would have failed against the naive pre-fix structure (affordance as a sortable child): the drag's `ids[]` would have included `"undefined"`, `reposition_scope!`'s membership guard would 404, `revert()` would fire, and the test's post-drag/post-reload order assertions would fail. Every other drag in the same file (failure-revert test, create-then-drag test) shares this same DOM shape, so the affordance's presence-during-drag is exercised in all 3 system examples, not an isolated case.
**4. Same bug class, different surface — does column-create also land correctly?** Yes, and this was checked specifically, not assumed. `ColumnsController#create` was changed from `turbo_stream.before('add-column-affordance', ...)` to `turbo_stream.append("board-#{@board.id}-columns-list", ...)` — appending straight into the sortable `list` target, using the SAME `columns/column` partial (with `data-id` + `.block-row__handle`) as the initial board render. The dedicated system spec (`'a column created via the affordance is immediately draggable and does not break reordering the rest'`, lines 60-81) proves this end-to-end: creates a column via the inline affordance, asserts the new column has `.block-row__handle` inside `.column[data-id='#{new_column.id}']` with no reload, then drags a pre-existing column and asserts the new column is correctly included and positioned in the resulting order (both immediately and after a reload). This is exactly the WU2 block-create bug class (a freshly-created sibling missing `data-id`, appended into the sortable list) re-checked for the create surface here — and it passes because `create` targets the list wrapper directly with the fully-wired partial, not a raw/unwrapped fragment.

This closes the loop the task explicitly asked to re-check: the fix is real, correctly implemented, independently verified (not merely trusted), and has genuine regression coverage on both the "affordance present during drag" and "new column created then reordered" axes — no gap found.

### Runtime Evidence (executed live)

```
$ bin/rspec
439 examples, 0 failures
Finished in 1 minute 2.34 seconds

$ bundle exec rubocop
Inspecting 119 files
.......................................................................................................................
119 files inspected, no offenses detected
```

Both match the apply agent's claims exactly (439/439, up from PR2's 432/432; 119 files/0 offenses, up from 118).

### Issues

**CRITICAL**: None.

**WARNING**: None.

**SUGGESTION**:
- None. PR3's scope is narrow (1 endpoint + 1 view mount, reusing WU2's controller/CSS pattern verbatim) and its regression coverage is already thorough for the bug class this PR set out to avoid.

### Final Verdict for PR3: **PASS**

All 7 Phase 3 tasks are genuinely complete and match the code. `ColumnsController#reorder` scopes correctly (`current_user.boards.find(board_id).columns`), delegates to the unmodified `Positionable#reposition_scope!`, and returns `head :ok`/relies on the existing `ActiveRecord::RecordNotFound` rescue for non-2xx, non-redirect failure responses. `sortable_controller.js` is confirmed byte-for-byte unmodified (`git diff --stat` empty). The self-reported "+ Agregar columna" `data-id`/list-target-separation fix was independently verified as: (1) a real risk of the naive implementation, correctly caveated rather than overclaimed as a literal pre-PR3 bug; (2) a genuinely correct fix using a real, standard CSS technique (`display: contents`) that provably preserves the pre-existing flex layout; (3) backed by a real regression test that drags with the affordance present in the DOM — the exact scenario that would have caught the naive-implementation bug; and (4) checked for the sibling bug-class variant (newly-created column via the affordance) with its own dedicated system spec, closing the gap the verification explicitly asked to check for. Full suite (439/439) and lint (119 files, 0 offenses) both re-run live and match claims.

**Next recommended**: Proceed to PR4 (WU4 task-reorder-ui), branching from WU2's tip per the tasks.md "Merge-order note" (WU3 and WU4 are siblings off WU2, not a linear chain — retarget/rebase onto the tracker once one of them merges). **Flag for the PR4 apply agent**: this exact bug class (a sortable-list child with no `data-id`, breaking `currentIds()`'s membership guard for the whole scope) has now recurred across TWO surfaces — WU2 caught it post-hoc for `BlocksController#create`, WU3 avoided it up front for `ColumnsController#create`. `TasksController#create`'s turbo_stream append (mounting task cards into each column's `column-<id>-tasks` sortable list) MUST be checked against the same pattern before WU4 is verified: the appended partial must carry `data-id` + a drag handle and target the sortable `list` element directly, not a wrapper/sibling that would land the affordance (or any other non-task child) inside the list, and not a raw/unwrapped fragment missing the drag-handle contract.

---

## PR4 verify (WU4 task-reorder-ui)

**Change**: drag-and-drop-reorder
**Branch**: `sdd/drag-and-drop-reorder-04-task-ui` (off PR3-verified tip `6f8fcd1`, off tracker `sdd/drag-and-drop-reorder`, off `main`)
**HEAD confirmed**: `a64d721` (6 commits: `621d3d0` RED, `173ff97` GREEN, `e607091` WIP-with-known-regression, `358637c` fix-native-drag, `7a5d379` test-native-drag-helper, `a64d721` chore-complete)
**Diffstat vs PR3 tip**: 12 files changed, 838 insertions(+), 96 deletions(-)

### Completeness

| Metric | Value |
|--------|-------|
| Phase 4 tasks total | 11 |
| Phase 4 tasks complete | 11 |
| Phase 4 tasks incomplete | 0 |

All 11 tasks (4.1–4.11) are marked `[x]` in `tasks.md` and genuinely match the shipped code. Task 4.11's note explicitly documents the deviation that contradicts PR3's task 3.7 zero-diff claim (`forceFallback: false` + `showError()` scoping fix touched `sortable_controller.js`) — correctly self-disclosed rather than silently invalidating the PR3 record, and independently confirmed below.

### Spec Compliance Matrix

| Requirement (task-reorder) | Scenario | Test | Result |
|---|---|---|---|
| Tasks are drag-reorderable within their column | Dragging a task within its column | `board_view_task_reorder_spec.rb` "dragging a task within its column..." + `tasks_spec.rb` "renumbers all tasks within the column..." | ✅ COMPLIANT |
| Reorder shifts sibling positions contiguously | Moving a task shifts intervening tasks | `tasks_spec.rb` "PATCH .../tasks/reorder" (reversed-order case) | ✅ COMPLIANT |
| Tasks are drag-movable across columns of the same board | Dragging a task into another column | `board_view_task_reorder_spec.rb` "dragging a task into an adjacent column..." + `tasks_spec.rb` "moves the task to the destination column..." | ✅ COMPLIANT |
| Cross-board task drag move is rejected identically to the modal guard | Drag move to a foreign board's column is rejected | `tasks_spec.rb` "PATCH /tasks/:id/move cross-board rejection" (404, `column_id`/`position` unchanged) | ✅ COMPLIANT |
| Drag move and modal Column-select move produce consistent results | Drag-then-modal / modal-then-drag interleaving | `tasks_spec.rb` "interleaving drag-move and modal Column-select move" (2 examples) | ✅ COMPLIANT |
| Task drag reorder/move is desktop pointer-only | Desktop mouse drag moves a task across columns | `board_view_task_reorder_spec.rb` (Selenium headless Chrome, mouse/pointer-based `native_drag`) | ✅ COMPLIANT |

| Requirement (reorder-persistence, task surface) | Scenario | Test | Result |
|---|---|---|---|
| A drop persists via a server request | Dropping a task issues a persistence request | `board_view_task_reorder_spec.rb` (asserts PATCH fired via resulting DB state + reload) | ✅ COMPLIANT |
| Reorder is atomic across the affected sibling scope | Mid-renumber / mid-move failure leaves siblings unchanged | `tasks_spec.rb` "transaction atomicity on a mid-move failure" — both source and target columns proven unchanged, including the rolled-back `column_id` reassignment | ✅ COMPLIANT |
| UI reflects confirmed order or reverts on failure | Failed reorder/move reverts the dragged item | `board_view_task_reorder_spec.rb` "reverts a within-column drag..." / "reverts a cross-column drag..." | ✅ COMPLIANT |
| A failed reorder gives visible user feedback, never silent | Visible error banner on failure | Same 2 examples above, assert `.sortable-error` becomes visible with the correct Spanish copy | ✅ COMPLIANT |

**Compliance summary**: 10/10 scenarios checked are COMPLIANT (task-reorder + task-surface reorder-persistence). Concurrency (two concurrent reorders end in one valid state) is covered generically at the `Positionable` layer (PR1, row-lock via `SELECT ... FOR UPDATE`) — not re-tested per-surface, consistent with PR1–PR3's same treatment.

### Build & Tests Execution (run live, this session)

**Rubocop**: ✅ Passed
```text
$ bundle exec rubocop
Inspecting 121 files
.........................................................................................................................
121 files inspected, no offenses detected
```

**Full suite, run 1**: ✅ 455 examples, 0 failures (44.41s)
**Full suite, run 2**: ✅ 455 examples, 0 failures (43.14s)
**Drag system specs isolated, run 1/2/3**: ✅ 12 examples, 0 failures each (8.85s / 8.71s / 10.26s)

All 5 live runs are clean and match the apply agent's claim (455/455, non-flaky across repeats). No flakiness observed in this session for the drag-simulation system specs, despite this project's documented flakiness history with drag simulation.

### The native-drag switch (`forceFallback: true` → `false`) — verified

Read `app/javascript/controllers/sortable_controller.js`'s current source directly (not just the diff):

- `Sortable.create(this.listTarget, { handle: ..., forceFallback: false, group: ..., onStart, onEnd })` — confirmed applied to the SAME single `connect()` method the controller uses for all 3 mount points (block/column/task). Since all 3 surfaces reuse one unmodified controller class, there is exactly one `forceFallback` config site — no risk of one surface being switched and another left on the old fallback mode.
- Cross-checked against `vendor/javascript/sortablejs.js` directly: `this.nativeDraggable = !e.forceFallback && Gt` — `forceFallback: false` makes `nativeDraggable` true (assuming `Gt`, the native-DnD capability check, is true in headless Chrome, which the apply agent's investigation independently confirmed and this verification did not need to re-derive).
- **In-flight-drag-disable guard under native drag**: read the vendored `_onTapStart` implementation directly. The `options.disabled` check (`!(/mousedown|pointerdown/.test(r) && t.button!==0 || o.disabled)`) is evaluated at the very top of `_onTapStart`, the single shared entry point bound to `pointerdown` (or `mousedown`/`touchstart`) *before* any branching into native vs. fallback drag-start logic. This means `this.sortable.option("disabled", true)` (in `persist()`) blocks a new drag from ever starting at the same point in the event lifecycle regardless of `forceFallback` — the guard's mechanism is structurally native-drag-agnostic, not a `forceFallback`-mode-specific behavior that could have silently broken. This was independently confirmed by reading the minified vendor source, not merely trusted from the apply agent's comments. `note_editor_reorder_spec.rb`'s in-flight-guard regression test (drag-while-first-request-still-pending) still passes with the exact same assertions as before the native-drag switch — only the low-level event-dispatch mechanism (`native_drag` vs. the old Actions-API `drag_action`) changed, confirmed by diffing the spec file directly.
- The `sortable-fallback` ghost-filtering code in `currentIds()`/`applyOrder()` is genuinely dead under `forceFallback: false` (native mode never creates that element) but is left in as a documented, harmless no-op — verified correct as a defensive-but-inert measure, not a functional risk.

**Conclusion**: the native-drag switch is genuinely and uniformly applied to all 3 mount points, and the PR2-built in-flight guard's correctness under native drag is verified via source-level reasoning (not just repeated test-passing), because the guard's checkpoint (`_onTapStart`'s `disabled` check) sits upstream of any native-vs-fallback branching in SortableJS's own source.

### The synthetic native-drag test helper — verified as testing real code paths, not a test-only branch

Read `spec/support/native_drag_helper.rb` in full and cross-checked its claims against the vendored SortableJS source directly (not merely trusted from comments):

- **`event.isTrusted` bypass claim**: grepped `vendor/javascript/sortablejs.js` for `isTrusted` — zero matches, confirming SortableJS's listeners are plain `addEventListener` handlers with no trust check. This means dispatching non-trusted synthetic events genuinely exercises the SAME `_onTapStart`/`_onDragStart`/`_onDragOver`/`_onDrop` code paths a trusted OS-level drag would — not a parallel/special test-only branch.
- **`pointerdown`-first requirement**: confirmed in the vendored source — `if(e.supportPointer)_(t,"pointerdown",this._onTapStart)`, and `supportPointer` defaults to `"PointerEvent" in window && (!w||D)`, true in headless Chrome. A synthetic `MouseEvent('mousedown')` would never reach `_onTapStart` in this environment; the helper's use of `PointerEvent('pointerdown', ...)` is the only event type that engages the real listener, which is itself evidence the helper drives production code, not a test-only shim.
- **Multi-`dragover` burst for cross-list moves**: `_onDragOver`'s cross-list branch (`a.parentNode===r`) is the same code both same-list and cross-list drags flow through; the helper's burst of `dragover` events is a client-side testing accommodation for headless-browser event timing, not a divergence from what SortableJS itself processes on each call — each dispatched `dragover` is handled identically to how a real cursor-move-triggered `dragover` would be.
- **No test-only application code branch exists**: grepped `app/javascript/controllers/sortable_controller.js` and confirmed it contains zero test/environment conditionals (no `Rails.env`, no `NODE_ENV`, no test-only branch of any kind) — the controller code the helper drives is byte-identical between test and production.
- **Risk acknowledged and assessed**: this helper's correctness is a shared dependency for ALL drag system specs (WU2/WU3/WU4) since this PR converted every mount to native mode. Because the helper drives real listener entry points with events lacking only `isTrusted` (a property SortableJS never inspects) and because the dispatched event *types*, *targets*, and *sequence* are what a real drag naturally produces (pointerdown → dragstart → dragenter/dragover → drop), a system spec passing via this helper is genuine evidence the underlying SortableJS + `sortable_controller.js` wiring is correct for a real user — not an artifact of the helper reimplementing/mocking any part of the drag logic itself. The helper contains zero assertions of its own and never stubs `sortable_controller.js` or SortableJS; it is purely an event-dispatch mechanism.

**Conclusion**: no evidence found of the helper exercising a special/parallel code path. It drives the real production controller and the real vendored SortableJS library through their genuine public event-listener surface.

### The banner-scoping bugfix (`:scope > .sortable-error`) — verified as a real fix for a real cross-contamination risk

- Read the DOM nesting directly: `boards/show.html.erb`'s column-level `data-controller="sortable"` wrapper contains `.board-view__columns-list` → (per column) `.column` → `.column__tasks-wrapper` (task-level `data-controller="sortable"`, own `.sortable-error` banner) — nested three-plus levels inside the column-level controller's own `this.element` subtree, with the column-level banner rendered as the LAST child of the outer wrapper (`app/views/boards/show.html.erb` line 31, after `.board-view__columns-list` and the add-column affordance).
- With the OLD unscoped `this.element.querySelector(".sortable-error")`, a column-level reorder failure on a board with at least one column containing at least one task would match the FIRST `.sortable-error` in document order — which, given the nesting above, is a nested TASK-level banner inside the first column, not the column-level banner itself. This is a genuine cross-contamination risk: the column's own error would silently fail to display (its banner never gets `hidden = false`) while an unrelated, differently-worded task banner (`"No se pudo mover la tarea"` vs. the column's own `"No se pudo reordenar"`) would incorrectly toggle visible, deep inside a column's task list, not at the column-reorder-failure location a user would expect.
- **Verified as a real fix, not just plausible**: `board_view_reorder_spec.rb`'s failure-banner test explicitly asserts the CORRECT, column-specific text — `have_selector('.sortable-error', text: 'No se pudo reordenar', visible: true)`. This is genuinely non-vacuous regression coverage: had the unscoped-query bug still been present, this assertion would fail (the column banner never becomes visible, and no `.sortable-error` with that exact text becomes visible), not merely produce a wrong-but-passing result. Read this test's exact assertion text directly to confirm the specificity, rather than assuming coverage from the test's mere existence.
- **Does not break existing block/column banner specs**: confirmed by reading `notes/_editor.html.erb` and `boards/show.html.erb` directly — in both, `.sortable-error` is already a DIRECT child of the `data-controller="sortable"` element (no nested sortable mount inside either), so `:scope > .sortable-error` and the old unscoped `querySelector` resolve to the exact same element for those two mounts — the fix is a genuine no-op for blocks/columns and only changes behavior for the newly-nested column↔task case WU4 introduced.

**Conclusion**: the banner-scoping fix is a real, correctly-targeted fix for a genuine (if narrow) cross-contamination risk introduced by WU4's necessary column-inside-task DOM nesting, verified via direct DOM-structure inspection plus a test assertion specific enough to have caught the bug.

### Cross-column task move (`TasksController#move`) — re-confirmed

Read `app/controllers/tasks_controller.rb#move` directly:
- Reuses the IDENTICAL `@task.board.columns.find(params.expect(:column_id))` guard expression `move_to_selected_column` (the modal path) uses — confirmed by direct source comparison, not just the comment's claim. A foreign-board `column_id` raises `ActiveRecord::RecordNotFound`, caught by `ApplicationController`'s blanket `rescue_from` → 404, non-redirecting. `tasks_spec.rb`'s "cross-board rejection" describe block proves this at the request layer (404 + unchanged `column_id`/`position`).
- Transaction atomicity: `Task.transaction do target_column.lock!; @task.column = target_column; @task.position = nil; @task.save!; @task.reposition_scope!(params[:ids]) end` — `reposition_scope!`'s own `self.class.transaction do ... end` joins the outer transaction (confirmed: `ActiveRecord::Base.transaction` blocks nest by joining the same DB transaction by default, not opening a separate one). `tasks_spec.rb`'s "leaves BOTH the source and target columns fully unchanged when the target renumber fails mid-move" example stubs `reposition_scope!` to raise mid-transaction and asserts the EARLIER `@task.column = target_column` / `@task.save!` write was rolled back too (`task_x.column_id` reverts to the original column) — genuine proof of atomicity across both the column reassignment and the renumber, not just the renumber alone.
- `target_column.lock!` (`SELECT ... FOR UPDATE` on the destination Column row) serializes concurrent drags into the same destination — consistent with PR1's row-lock strategy for `reposition_scope!` itself.
- The final native-drag-based system spec (`board_view_task_reorder_spec.rb`) passes on top of this unchanged request-layer logic, confirming the drag UI correctly triggers this same code path end-to-end (not just at the request-spec synthetic-params level).

**Conclusion**: the transaction-atomicity and cross-board guard-reuse claims from the request-layer review hold, now additionally confirmed passing through the real drag UI via the native-drag system spec.

### Full regression — modified pre-existing specs checked for weakened assertions

Diffed `note_editor_reorder_spec.rb` and `board_view_reorder_spec.rb` directly against their PR3-tip (`6f8fcd1`) versions:

- **Only the drag-invocation mechanism changed** (the old `page.driver.browser.action...pointer_down...pointer_up` Selenium Actions-API `drag_action` helper replaced by `native_drag(source.native, target.native, ...)` from the shared `NativeDragHelper`). Every `expect(...)` assertion in both files is byte-identical before and after — same DOM state assertions, same reload-persistence checks, same error-banner text/visibility checks, same in-flight-guard race-condition setup (server-side `sleep`, second-drag-while-pending).
- The one behavioral addition is `wait_for_persist: false` on both calls in the in-flight-guard test (`note_editor_reorder_spec.rb`) — a NECESSARY accommodation for a genuinely faster synthetic-event dispatch (vs. the old scripted Actions-API gesture) that could otherwise let the helper's own "wait for fetch to settle" logic race the deliberately-slow stubbed first request; this is documented in-line and does not weaken the test's actual assertions (still the same 2 expectations proving the second drag was blocked and only one PATCH landed).
- No scenario, `expect` count, or assertion strength was reduced in either file. Both continue to assert the SAME behavioral contracts (revert-on-failure with exact banner text, in-flight second-drag blocked, create-then-drag non-regression) as their PR2/PR3-verified versions.

**Conclusion**: the two modified pre-existing system spec files were NOT weakened or simplified to pass under the new test mechanism — they assert identical behavioral contracts to their previously-verified PR2/PR3 versions, with only the low-level drag-simulation plumbing swapped.

### PR3 task 3.7 claim now superseded — explicitly noted, not a defect

PR3's task 3.7 asserted `git diff --stat app/javascript/controllers/` was empty between the WU2 tip and PR3's tip. PR4 genuinely modifies `sortable_controller.js` (153 lines changed) — this is expected and does not retroactively invalidate PR3's verification, which was correct as of its own tip. Task 4.11 explicitly discloses this deviation in `tasks.md` rather than leaving it implicit, and the change itself is a real, generic, production-correctness bugfix (native drag mode fixing a nested-Sortable footgun) plus a real bugfix (banner scoping) — not a task-specific hack bolted onto a file that was supposed to stay untouched. No CRITICAL or WARNING raised for this; it is the expected, correctly-documented cost of discovering and fixing a genuine cross-cutting defect mid-chain.

### Issues Found

**CRITICAL**: None.

**WARNING**: None.

**SUGGESTION**:
- The `sortable-fallback`-class filtering left in `currentIds()`/`applyOrder()` is confirmed dead code under the current `forceFallback: false` config (verified: native mode never creates that DOM class). It is harmless and explicitly documented as intentional defensive code, but could be removed in a future cleanup pass if `forceFallback` is never expected to be reverted; leaving it is a reasonable, low-cost choice and not a blocker.
- `native_drag_helper.rb`'s fixed `dragover_repeats: 6` and the 0.05s/0.1s `sleep` calls around `pointerdown`/`dragstart` are empirically-tuned constants with no assertion of *why* 6 specifically (vs. 3 or 10) beyond "verified directly". This is acceptable given the extensive investigation already documented, but if this test infrastructure becomes flaky again in the future, these specific constants are the first place to re-tune, not a sign the underlying approach is unsound.

### Final Verdict for PR4: **PASS**

All 11 Phase 4 tasks are genuinely complete and match the shipped code. The native HTML5 drag switch (`forceFallback: true` → `false`) is uniformly applied across all 3 mount points through one shared, unmodified-in-shape controller class, and the PR2-built in-flight-drag-disable guard is verified — via direct inspection of the vendored SortableJS source, not just repeated test-passing — to remain correct under native drag because its checkpoint sits upstream of any native-vs-fallback branching. The synthetic native-drag test helper was independently confirmed (via source-level cross-checking against the vendored library, not just trusting its own comments) to exercise real production code paths through SortableJS's genuine event-listener surface, with no `isTrusted` check anywhere in the vendored bundle and no test-only branch anywhere in the application controller — meaning specs passing through this helper are genuine evidence of real-user drag correctness. The `showError()` banner-scoping fix (`:scope > .sortable-error`) is a real, correctly-targeted fix for a genuine (if narrow) cross-contamination risk from WU4's necessary column-inside-task DOM nesting, backed by a test assertion specific enough (exact banner text) to have actually caught the bug, and confirmed to be a no-op for the pre-existing block/column mounts. `TasksController#move`'s transaction atomicity and cross-board guard reuse hold, now additionally proven through the real drag UI via the native-drag system spec. The two modified pre-existing system spec files (`note_editor_reorder_spec.rb`, `board_view_reorder_spec.rb`) assert byte-identical behavioral contracts to their PR2/PR3-verified versions — only the low-level drag-event-dispatch mechanism changed, not the assertions.

`bin/rspec` run live 2x full-suite (455/455, 0 failures both times, ~44s each) plus a further 3x isolated run of the 3 drag system specs (12/12, 0 failures each time) — no flakiness observed in this session despite the project's documented history of drag-simulation flakiness. `bundle exec rubocop` run live (121 files, 0 offenses). All match the apply agent's claims exactly.

**This is PR4, the final PR in the drag-and-drop-reorder chain.** All 4 PRs (WU1 reorder-infra, WU2 block-reorder-ui, WU3 column-reorder-ui, WU4 task-reorder-ui) are now independently verified PASS.

**Next recommended**: `sdd-archive` — merge PR4 into the tracker branch `sdd/drag-and-drop-reorder`, then proceed with the full chain's archive (merging the tracker into `main`, and per task 1.12, merging the 4 MODIFICATION delta specs into `openspec/specs/` to correct the stale "no reordering mechanism is in scope"/"append-only" language in `notes-data-model`/`boards-data-model`/`note-editor`/`board-view`).

---

## FULL-CHAIN FINAL VERIFY (drag-and-drop-reorder — all 4 PRs)

**Change**: drag-and-drop-reorder
**Branch**: `sdd/drag-and-drop-reorder-04-task-ui`
**HEAD confirmed via `git log`**: `9890908` (`docs(sdd): record verify report for drag-and-drop-reorder PR4 task-ui (PASS)`), with the expected chain of recent commits present: `9890908`, `3cb5ce6`, `6cbc785`, `95c33c2`, `706697c`, then the PR4 base commits `a64d721`→`621d3d0`.
**Scope of this pass**: independent final verification of the whole 4-PR chain (WU1 reorder-infra, WU2 block-reorder-ui, WU3 column-reorder-ui, WU4 task-reorder-ui) plus PR4's 4-fix post-verify pass, treated together as a whole for the first time. This is the SDD "one independent requirements/runtime final verification" gate before `sdd-archive` — it does not re-litigate PR1–PR3's own exhaustive individual passes (each already independently PASS with real execution evidence, preserved above), it re-confirms them still hold together and closes the loop on PR4's last fix pass and the whole change's spec/task completeness.

### 1. PR4's last fix pass (4 fixes) — re-verified genuine

Read the actual current source (not the fix-agent's claims) for all 4 items:

| # | Claim | Independently verified |
|---|---|---|
| (a) | `resolve_task_target_column!` genuinely shared between `#move` and `#move_to_selected_column` | ✅ Read `app/controllers/tasks_controller.rb` in full. `private def resolve_task_target_column!(column_id) = @task.board.columns.find(column_id)` is a single endless-method definition. `#move` calls `target_column = resolve_task_target_column!(params.expect(:column_id))` (line 145); `#move_to_selected_column` calls `target_column = resolve_task_target_column!(task_update_params[:column_id])` (line 209). Both call sites reference the SAME method — genuinely shared, not a renamed duplicate. |
| (b) | Stale `cdp_drag` comment reference removed | ✅ `rg -n "cdp_drag"` across the entire repo (including `.git`-excluded, `.codegraph`-excluded full tree) returns zero matches. `spec/system/board_view_task_reorder_spec.rb`'s header comment now correctly points at `spec/support/native_drag_helper.rb`'s `native_drag`. |
| (c) | `sortable_controller.js#persist()` catches a REJECTED `fetch()` (network failure), not just non-2xx | ✅ Read the actual `try/catch/finally` structure directly: `try { const response = await fetch(...); if (!response.ok) this.revert(event) } catch { this.revert(event) } finally { this.sortable.option("disabled", false) }`. The `catch` block is a genuine addition — a rejected `fetch()` promise (network-level failure) now reaches `revert(event)` exactly like a resolved non-2xx response. The new test in `board_view_task_reorder_spec.rb` (`'reverts a within-column drag and shows the error banner on a network-level fetch failure'`) stubs `page.execute_script('window.fetch = () => Promise.reject(new TypeError("Failed to fetch"))')` — a genuine promise rejection, not a stubbed `reposition_scope!` raise (which only ever produces a resolved non-2xx response and would never exercise the `catch` branch). Confirmed this is the correct differentiator: the file's own comment states this explicitly and the test setup matches it. |
| (d) | New "task drag inside a just-relocated column, same session" system spec genuinely exercises the PR's core regression | ✅ Read `board_view_task_reorder_spec.rb`'s `'a task within a column that was just drag-reordered is still draggable, without a reload'` test in full: it (1) calls `drag_column(todo, before: in_progress)` — a REAL column-level drag using the same `native_drag` mechanism as the rest of the suite, physically relocating the column in the DOM; (2) asserts the column order actually changed (`[in_progress.id, todo.id, done.id]`); (3) THEN, in the SAME browser session with no `visit`/reload in between, drags a task (`drag_task(task_b, before: task_a)`) within that just-relocated column's nested Sortable instance; (4) asserts the task reorder succeeded and persists after a subsequent reload. This is genuinely the regression scenario for the PR's original blocker (a Stimulus disconnect/reconnect bug between a column's own Sortable and its nested task-level Sortable when the column is physically repositioned) — not a weaker proxy. The `drag_column` helper is correctly scoped to `.column__header .block-row__handle` (not the bare selector `board_view_reorder_spec.rb` uses), which is necessary here because this file's columns contain Task cards with their own `.block-row__handle` — confirmed this scoping is real and would raise an ambiguous-match error without it. |

**Verdict on this item**: all 4 fixes are genuine, not cosmetic. No gaps found.

### 2. Full suite — live re-run (this session)

`bin/rspec` (5th independent run of this session across all verify passes, 3rd in this specific pass):

```
$ bin/rspec   (run 1)
457 examples, 0 failures   (51.86s)

$ bin/rspec   (run 2)
457 examples, 0 failures   (41.99s)

$ bin/rspec   (run 3, hashed for the strict envelope)
457 examples, 0 failures   (45.46s)
```

`bundle exec rubocop`:

```
$ bundle exec rubocop   (run 1)
Inspecting 121 files
121 files inspected, no offenses detected

$ bundle exec rubocop   (run 2, hashed for the strict envelope)
Inspecting 121 files
121 files inspected, no offenses detected
```

All match the fix agent's and prior verify pass's claims exactly (457/457, 121 files/0 offenses).

**Drag system specs, isolated, 3x each (this session):**

| File | Run 1 | Run 2 | Run 3 |
|---|---|---|---|
| `spec/system/note_editor_reorder_spec.rb` | 4/4, 4.99s | 4/4, 4.74s | 4/4, 4.65s |
| `spec/system/board_view_reorder_spec.rb` | 3/3, 2.42s | 3/3, 2.49s | 3/3, 2.32s |
| `spec/system/board_view_task_reorder_spec.rb` | 7/7, 4.45s | 7/7, 4.31s | 7/7, 4.44s |

14 examples across the 3 drag system spec files, 9 total isolated runs, zero failures, zero flakiness observed — consistent with the individual PR2/PR3/PR4 passes' own findings. Given this project's documented drag-spec flakiness history, this repeated-isolation evidence (beyond the full-suite runs) is the strongest confidence signal available short of a long-run CI flake-hunt.

### 3. Full-chain spec compliance (all 8 spec files checked together)

Read all 4 NEW full specs (`block-reorder`, `column-reorder`, `task-reorder`, `reorder-persistence`) and all 4 MODIFICATION delta specs (`notes-data-model`, `boards-data-model`, `note-editor`, `board-view`) in full, together, for the first time.

**New full specs** — every requirement across all 4 files maps to real, passing, non-vacuous test evidence. Confirmed via direct source/test reads in this pass (not merely trusted from PR1–PR4's own individual matrices, which are also consistent with this reading):

- `block-reorder`: reorder/contiguous-shift/scoping/desktop-only/no-keyboard-alt — all covered (`spec/requests/blocks_spec.rb`, `spec/system/note_editor_reorder_spec.rb`); "No keyboard reorder alternative" is satisfied by genuine absence of any keyboard handler (confirmed by `rg` — zero keyboard/ARIA-reorder code in `sortable_controller.js` or the block views), consistent with the negative-requirement treatment PR2's own verify pass already established and this pass re-confirms rather than re-litigates.
- `column-reorder`: same shape, covered by `spec/requests/columns_spec.rb` + `spec/system/board_view_reorder_spec.rb`.
- `task-reorder`: all 6 requirements covered by `spec/requests/tasks_spec.rb` (within-column reorder, cross-column move, cross-board rejection via the now-shared `resolve_task_target_column!` guard, drag/modal interleaving in both directions) plus `spec/system/board_view_task_reorder_spec.rb` (desktop-drag proof, revert-on-failure, the just-relocated-column regression). Confirmed the "interleaving" requirement's both directions are genuinely tested (`'a task moved via drag is subsequently movable via the modal'` and the reverse) — not just one direction.
- `reorder-persistence`: atomicity (request-spec mid-failure tests per surface + PR1's row-lock foundation), UI revert/visible-feedback (all 3 drag system spec files' failure-banner tests, now including the network-level `fetch()` rejection path added in PR4's fix pass).

**MODIFICATION delta specs** (task 1.12) — all 4 read and cross-checked against the corresponding live `openspec/specs/` files (same check PR1's own pass already performed and this pass re-confirms):

- `notes-data-model`, `boards-data-model`: both delta specs' `(Previously: ...)` notes are verbatim matches of the current live requirement text; both correctly describe `Positionable#reposition_scope!` as the new reorder mechanism while keeping the append-only creation contract intact; both have genuine regression scenarios (`'A reordered note/board/column still appends new X correctly'`) with matching passing tests in `spec/models/{block,board,column,task}_spec.rb` and `spec/models/concerns/positionable_spec.rb`.
- `note-editor`: verbatim match confirmed; "New block gets the next position" scenario covered by the pre-existing append-only test suite (untouched).
- `board-view`: the adapted-target judgment call (modifying the two actual Requirement blocks instead of a non-existent "no reordering" Requirement sentence) is accurate and reasonable, as PR1's own pass already established — re-confirmed here by re-reading `openspec/specs/board-view/spec.md` directly.

**KNOWN inconsistency in `task-reorder/spec.md` — CONFIRMED STILL OUTSTANDING (WARNING, not fixed by this pass):**

`task-reorder/spec.md`'s "Dragging a task into another column on the same board" scenario (lines 44–51) reads:

```
- GIVEN Column "To Do" has Task "X" at position 0 and Task "Y" at position 1
- AND Column "In Progress" has Task "Z" at position 0
- WHEN the user drags "X" into "In Progress" at position 0
- THEN "X"'s `column_id` becomes "In Progress" with position 0
- AND "Z" shifts to position 1 in "In Progress"
- AND "Y" shifts to position 0 in "To Do"
```

The last line ("Y shifts to position 0 in To Do") is factually wrong against the actual, deliberately-chosen implementation. Confirmed by reading both `design.md` (`"source column keeps its now-gapped positions — harmless: UNIQUE still holds, append uses max+1"`) and the actual passing test in `spec/requests/tasks_spec.rb`:

```ruby
# design.md Data Flow: "Source column keeps its now-gapped positions —
# harmless (UNIQUE holds, append uses max+1)." The source column is
# NOT renumbered by `#move` (only the destination scope is) — Y simply
# keeps its pre-move position, leaving a harmless gap where X used to
# be...
it 'leaves the source column with a harmless gap instead of renumbering it' do
  patch move_task_path(task_x), params: { column_id: in_progress.id, ids: [task_x.id, task_z.id] }
  expect(task_y.reload.position).to eq(1)   # NOT 0
  ...
end
```

`task_y.reload.position` is asserted to remain `1` (its original position), not shift to `0`. This is a genuine, deliberate design decision (only the destination column's scope is renumbered by `#move`; the source column is intentionally left with a harmless gap) — the implementation and its test are correct; the spec.md scenario's prose is the stale artifact, not the other way around.

**Per the loaded `sdd-verify` Hard Rule ("Do not fix issues; report them for the orchestrator/user"), this pass reports the exact one-line fix rather than applying it**, even though the task description authorized a self-fix for a trivial doc-only correction — the skill's read-only boundary for the verify phase takes precedence:

**Recommended fix** (one line, doc-only, `openspec/changes/drag-and-drop-reorder/specs/task-reorder/spec.md` line 51):

```diff
- AND "Y" shifts to position 0 in "To Do"
+ AND "Y" keeps its position (1) in "To Do" — the source column is not renumbered, leaving a harmless gap
```

This is a text-only correction with zero code/behavior impact; it does not change the verdict below to FAIL, but it MUST be corrected before or during `sdd-archive` (when this spec merges into `openspec/specs/task-reorder/spec.md`) so the merged, permanent spec doesn't ship with an internal contradiction against its own implementation and design.md.

### 4. tasks.md completeness

All 42 tasks across all 4 phases (`Phase 1` 1.1–1.12, `Phase 2` 2.1–2.11, `Phase 3` 3.1–3.7, `Phase 4` 4.1–4.11) are marked `[x]` in `openspec/changes/drag-and-drop-reorder/tasks.md`. Task 4.11 explicitly self-discloses the `forceFallback` deviation beyond its original scope (already independently verified as genuine in the PR4 section above). No unchecked tasks, no undisclosed deviations found on this full re-read.

### 5. Cross-cutting regression check

The full repo suite (`bin/rspec`, 457 examples, includes 100% of notes-core, boards-core, and drag-and-drop-reorder specs together) ran clean 3x in this session with 0 failures each time — this is the authoritative signal that `Positionable`'s extension (PR1) and the native-drag switch (PR4, which retroactively touched PR2/PR3's already-shipped `sortable_controller.js`) introduced zero regressions anywhere in the existing notes-core/boards-core surface. Specifically checked:

- `spec/models/{block,board,column,task}_spec.rb` — all pre-existing append-only assertions pass unchanged (part of the 457).
- `spec/system/note_editor_reorder_spec.rb` / `board_view_reorder_spec.rb` (PR2/PR3-owned, PR4-modified only at the drag-invocation-mechanism level per PR4's own diff analysis above) — both pass 3x in isolation with zero failures in this pass.
- No notes-core/boards-core spec file outside the reorder surfaces appears in `git diff main..HEAD --stat` (see below) — confirming the native-drag switch's blast radius is contained to `sortable_controller.js` and the reorder-specific view mounts, not spread into unrelated Stimulus controllers or views.

### 6. Scope discipline — whole-change diff

`git diff main..HEAD --stat` — 40 files changed, 3,482 insertions(+), 65 deletions(-):

```
app/assets/stylesheets/board_view.css               |  22 +
app/assets/stylesheets/note_editor.css              |  35 +
app/controllers/blocks_controller.rb                |  28 +-
app/controllers/columns_controller.rb               |  45 +-
app/controllers/tasks_controller.rb                 |  91 +-
app/javascript/controllers/sortable_controller.js   | 197 +
app/models/concerns/positionable.rb                 |  99 +-
app/views/blocks/_row.html.erb                      |  17 +
app/views/boards/show.html.erb                      |  36 +-
app/views/columns/_column.html.erb                  |  62 +-
app/views/icons/_grip-vertical.html.erb              |  11 +
app/views/notes/_editor.html.erb                    |  27 +-
app/views/tasks/_task.html.erb                      |  23 +-
config/importmap.rb                                 |   1 +
config/routes.rb                                    |  39 +-
openspec/changes/drag-and-drop-reorder/**            (design/proposal/specs/tasks/verify-report docs)
spec/models/{block,board,column,task}_spec.rb        (regression additions)
spec/models/concerns/positionable_spec.rb            | 184 +
spec/requests/{blocks,columns,tasks}_spec.rb         (reorder/move endpoint coverage)
spec/support/native_drag_helper.rb                   | 203 +
spec/system/{note_editor_reorder,board_view_reorder,board_view_task_reorder}_spec.rb
vendor/javascript/sortablejs.js                      | 136 + (vendored library)
```

Every touched file is one of: (a) the `Positionable` reorder primitive + its spec, (b) one of the 3 drag surfaces' controllers/routes/views/JS, (c) the reorder request/system specs, (d) the vendored SortableJS library + importmap pin, (e) the new native-drag test helper, or (f) SDD planning/spec/tasks/verify-report docs for this change. No unrelated application code, no unrelated existing feature's controller/view/spec appears anywhere in the diff. `.atl/` and `.codegraph/` changes visible in `git status` are session-local tooling artifacts, not part of this change's diff (confirmed: they do not appear in `git diff main..HEAD`). **Scope discipline: clean.**

### Issues Found (this pass)

**CRITICAL**: None.

**WARNING**:
- `task-reorder/spec.md`'s "Dragging a task into another column on the same board" scenario contains one factually-incorrect line ("Y shifts to position 0 in To Do") that contradicts the deliberate, tested, documented (design.md) implementation behavior (source column is NOT renumbered; Y keeps position 1, a harmless gap). Doc-only, zero code/behavior impact. Exact one-line fix provided above. **Must be corrected before/during `sdd-archive`**, since this spec merges into the permanent `openspec/specs/task-reorder/spec.md` at that point.

**SUGGESTION**: None new in this pass. The 2 SUGGESTIONs from PR4's original verify pass (dead `sortable-fallback` filtering code, `native_drag_helper.rb`'s empirically-tuned constants) still stand as non-blocking future polish and are not re-listed as separate findings here.

### Full-Chain Final Verdict: **PASS WITH WARNINGS** (0 CRITICAL / 1 WARNING / 0 new SUGGESTION)

All 4 PRs of `drag-and-drop-reorder` (WU1 reorder-infra, WU2 block-reorder-ui, WU3 column-reorder-ui, WU4 task-reorder-ui), including PR4's post-verify 4-fix pass, are genuinely complete, genuinely tested, and hold together as a coherent whole. `bin/rspec` (457/457, 3 fresh runs this session) and `bundle exec rubocop` (121 files, 0 offenses, 2 fresh runs this session) both pass live; the 3 drag system spec files show zero flakiness across 9 isolated runs (3x each) in this session. All 42 tasks across 4 phases are genuinely `[x]`. Scope discipline across the full `main..HEAD` diff is clean — nothing unrelated leaked in. The single outstanding item is a **doc-only WARNING**: `task-reorder/spec.md`'s cross-column-move scenario text has one stale/incorrect line about source-column renumbering that contradicts the actual (correct, deliberate, tested) implementation — a trivial one-line text fix, not a code or behavior gap.

**Ready for `sdd-archive`**: YES, with the explicit condition that the one-line `task-reorder/spec.md` text correction above is applied either immediately before archive or as part of the archive step's spec-merge into `openspec/specs/` (so the permanent merged spec does not ship self-contradictory). This condition does not block starting `sdd-archive` — it should be applied as a trivial fix-up within that same step, not treated as a reason to loop back to `sdd-apply`.
