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
