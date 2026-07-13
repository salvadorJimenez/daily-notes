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
