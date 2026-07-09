# Verification Report — notes-core (PR1: WU1 notes-data-model) — RE-VERIFY PASS 2

**Branch**: `sdd/notes-core-01-data-model` off tracker `sdd/notes-core` off `main` @ `adad48d`
**Follow-up to**: Engram `sdd/notes-core/verify-report` (first pass, id 71) — 1 CRITICAL, 3 WARNING, 1 SUGGESTION found; all claimed fixed in commit `95cf7ec`.
**Verdict**: **PASS** — 0 CRITICAL. PR1 is safe to close; proceed to PR2 (WU2 app-shell).

## 0. Topology check (re-confirmed)

- `main` @ `adad48d` is an ancestor of tracker `sdd/notes-core` (docs commit `6091bf1` only).
- `sdd/notes-core-01-data-model` branches off the tracker, now 8 commits deep, HEAD = `95cf7ec` (the fix commit).
- `git diff main sdd/notes-core-01-data-model --stat -- app/controllers app/views app/javascript config/routes.rb` → still only `app/controllers/users/registrations_controller.rb` (+1 line, `Log.warn` call). No product controllers/views/JS/routes. Scope discipline holds.

## 1. Test / lint evidence (fresh run, not trusted from prior pass)

- `bin/rspec`: **136/136 green**, single run, no flake. Grew from 134 → 136 as predicted (+2: the new `User` "associations" describe block in `spec/models/user_spec.rb`).
- `bundle exec rubocop`: **78 files inspected, 0 offenses**.

## 2. Fix-by-fix verification

### 2a. CRITICAL — production boot break — **FIXED, confirmed by live boot**

`git show 95cf7ec -- config/environments/production.rb`: the `JsonLogFormatter.new` assignment moved from top-level `Rails.application.configure` into `config.to_prepare { ... }` (runs after Zeitwerk autoloading is ready), with an inline comment explaining the boot-order footgun. `config.logger = ActiveSupport::Logger.new($stdout)` correctly stays outside the block (no autoload dependency).

Ran the actual boot check, captured stdout/stderr separately, and JSON-parsed the result:

```
$ RAILS_ENV=production SECRET_KEY_BASE=x bin/rails runner 'Log.info("boot check", ok: true)'
exit code: 0
stdout: {"timestamp":"2026-07-08T21:18:51.587Z","level":"INFO","service":"daily_todo_list","message":"boot check","ok":true}
stderr: (empty)
```

Parsed with `JSON.parse` — valid JSON, keys `["level","message","ok","service","timestamp"]` all present and correctly populated (`level: "INFO"`, `service: "daily_todo_list"`, `message: "boot check"`, `ok: true`, `timestamp` is a String). **Confirmed fixed, not just claimed** — production genuinely boots and the JSON formatter genuinely works end-to-end under `RAILS_ENV=production`.

### 2b. WARNING — `User` missing `has_many :folders/:notes/:blocks` — **FIXED, confirmed by spec run + source read**

`app/models/user.rb:32-34` now has:
```ruby
has_many :folders, dependent: :destroy
has_many :notes, dependent: :destroy
has_many :blocks, dependent: :destroy
```

Re-ran (not just read) `bin/rspec spec/models/user_spec.rb -f documentation`: 12/12 green, including the two new examples:
- `has many folders, notes, and blocks, all destroyed with the user` — asserts `reflect_on_association(...).macro == :has_many` and `.options[:dependent] == :destroy` for all three.
- `exposes a user-scoped lookup chain for authorization (current_user.blocks.find(id))` — builds a fresh `user` and a separate `other_user` with a real Folder→Note→Block chain, then asserts `user.folders/.notes/.blocks` are all empty **and** `other_user.blocks` `contain_exactly(block)`. This genuinely exercises the scoped-lookup pattern end-to-end (not a mock), and it passed on live execution.

### 2c. WARNING — `spec.md` said Note requires `name` — **FIXED**

`openspec/changes/notes-core/specs/notes-data-model/spec.md` lines 32-40 now correctly say `title` throughout ("Note MUST require a non-blank `title`", scenario title/GIVEN/THEN all use `title`). Grepped the whole file for `name` — the only remaining `name` mentions are for **Folder** (which genuinely has a `name` field, not a bug) at lines 15/17/19/21. Confirmed clean for Note.

### 2d. WARNING — `spec.md` said Block has a `type` enum — **PARTIALLY FIXED (new finding)**

The "Requirement: Block belongs to a note with a typed enum" section (lines 65-76) was correctly updated: now says `block_type`, plus an added explanatory sentence ("The field is named `block_type`, not `type` — Rails reserves `type` for Single Table Inheritance...").

**However**, grepping the full file for `type` turns up an adjacent, un-edited section that the fix commit missed: **"Requirement: Block content shape by type"** (lines 78-95) still uses the stale field name **three times**:
- line 80: `For `type = table`, `content` MUST conform to...`
- line 87: `GIVEN a Block with `type = table` and `content = { rows: 2, columns: 3, cells: [...] }``
- line 93: `GIVEN a Block with `type = table` and `content = { cells: [...] }` (no `rows`/`columns`)`

This is the exact same stale-prose bug class as 2c/the original SUGGESTION, just in a section the fix commit's diff (`git show 95cf7ec`) never touched — the commit only edited the "typed enum" requirement, not the "content shape by type" requirement two headings below it. Code is unaffected (Blocks::Content dispatcher and Block model use `block_type` correctly, already confirmed in pass 1) — this is documentation-only, same severity class as before. **Downgraded to WARNING** (not CRITICAL) because it has zero runtime/deploy impact, but it means the commit message's claim "spec.md prose was corrected to match the actual field names" is only partially true — 3 of what should have been ~6 corrections were missed in this file.

## 3. Re-confirmation of prior PASS findings (fresh run, not re-litigated from scratch)

- **Phase 1 (WU1) tasks 1.1–1.9**: all still `[x]` in `tasks.md`/apply-progress, code unchanged by `95cf7ec` (diff confirms fix commit only touched `app/models/user.rb`, `config/environments/production.rb`, `specs/notes-data-model/spec.md`, `spec/models/user_spec.rb` — nothing in the Folder/Note/Block/Blocks::Content layer). Still PASS.
- **FactoryBot (3a)** and **Bullet (3b)**: untouched by the fix commit, full suite (which exercises both) is green with `Bullet.raise = true` active in test env. Still PASS. The `build(:block, ...)` vs `create(:block, ...)` gotcha from pass 1 is unaffected and still stands as documented (non-blocking) WARNING.
- **Log/JsonLogFormatter unit specs (3c)**: `log_spec.rb` (6) + `json_log_formatter_spec.rb` (3) + call-site specs — all included in the 136/136 fresh full-suite run, still green.
- **Scope discipline**: re-confirmed in section 0 above — unchanged.

## Issues

### CRITICAL
None.

### WARNING
1. `spec/factories/blocks.rb`: `FactoryBot.build(:block, trait)` (unsaved) is invalid for every trait — inherent to the `before_validation` denormalization callback design, not a regression. Carried over from pass 1, unchanged, non-blocking.
2. `openspec/changes/notes-core/specs/notes-data-model/spec.md` "Requirement: Block content shape by type" section (lines 78-95) still references a bare `type` field 3 times (`type = table`) instead of `block_type`. Same bug class the fix commit addressed elsewhere in the same file but missed here. Documentation-only, zero code/deploy impact — trivial follow-up edit, does not need to block PR2.

### SUGGESTION
None new. (Pass 1's SUGGESTION about `type` vs `block_type` wording has effectively been absorbed into WARNING #2 above, since it's now a partial-fix situation rather than a pure not-yet-touched item.)

## Verdict

**PASS.** All items from the prior CRITICAL/WARNING list are resolved or downgraded with real runtime evidence:
- Production boot: fixed and independently re-verified via a live `RAILS_ENV=production` boot that emits and JSON-parses correctly.
- `User` associations: fixed and independently re-verified via live spec execution (scoped-lookup pattern genuinely works, not just declared).
- `spec.md` Note field name: fixed and confirmed clean via full-file grep.
- `spec.md` Block field name: mostly fixed; one un-edited section still has stale prose — downgraded to WARNING, no code/deploy impact, safe to defer to a follow-up doc touch (e.g., alongside PR2 or PR5 when notes-crud spec work is next touched).
- Full suite 136/136 green, rubocop 0 offenses, both re-run fresh (not trusted from the prior pass).

**PR1 (WU1 notes-data-model) is safe to consider closed.** No CRITICAL issues remain. Proceed to PR2 (WU2 app-shell) per `tasks.md`'s Phase 2 plan, based off `sdd/notes-core-01-data-model`.

---

# Verification Report — notes-core (PR2: WU2 app-shell)

**Branch**: `sdd/notes-core-02-app-shell` off PR1 tip `b48075a` off tracker `sdd/notes-core` off `main`
**HEAD**: `ecf8ca2` (preceded by `080e13f`)
**Mode**: Strict TDD
**Verdict**: **PASS** — 0 CRITICAL, 0 WARNING, 1 SUGGESTION.

## Completeness

| Metric | Value |
|---|---|
| Tasks total (Phase 2) | 7 |
| Tasks complete | 7/7, confirmed `[x]` on disk in `tasks.md` and matched against real code (not just checked off) |
| Tasks incomplete | 0 |

## Build & Tests Execution (fresh run, not trusted from apply report)

**Tests**: ✅ 147/147 passed (clean rerun, no flake)
```text
$ bin/rspec
...................................................................................................................................................
Finished in 4.98 seconds
147 examples, 0 failures
```
First run showed 1 failure in `spec/system/devise/registrations_spec.rb:43` (chromedriver crash in backtrace, ChromeDriver WebDriverError) — unrelated to this PR (auth registration flow, not touched by PR2). Re-ran in isolation: 6/6 green. Re-ran full suite again: 147/147 green. Confirmed the same known flakiness documented in PR1's evidence, not a regression.

**Rubocop**: ✅ 81 files inspected, 0 offenses.

**New PR2 spec files in isolation**: `bin/rspec spec/requests/notes_spec.rb spec/system/app_shell_spec.rb` → 11/11 green (6 request + 5 system).

## Spec Compliance Matrix (`specs/app-shell/spec.md`)

| Requirement | Scenario | Test | Result |
|---|---|---|---|
| NOTAS renders real Folder→Note tree | folders with notes nested when expanded | `notes_spec.rb` "renders the folder name and its notes" | ✅ COMPLIANT |
| NOTAS renders real Folder→Note tree | collapsed folder hides notes | `notes_spec.rb` "renders the folder row collapsed by default" | ✅ COMPLIANT (markup-level; visibility is CSS `.folder.collapsed .folder__body{display:none}`, verified in `sidebar.css`) |
| TABLEROS renders empty placeholder | shows placeholder, not error | `notes_spec.rb` "shows the placeholder text with no error" | ✅ COMPLIANT |
| Sections independently collapsible | collapsing NOTAS leaves TABLEROS unchanged | `app_shell_spec.rb` "toggles NOTAS and TABLEROS independently" | ✅ COMPLIANT |
| Sidebar middle reflows on collapse | both expanded split evenly | `app_shell_spec.rb` "gives NOTAS and TABLEROS an equal (50/50) share..." | ✅ COMPLIANT (real `getBoundingClientRect()` height comparison, `be_within(2)`) |
| Sidebar middle reflows on collapse | one collapsed, other expands past prior 50% | `app_shell_spec.rb` "grows the still-expanded sibling past its prior 50%..." | ✅ COMPLIANT — see "Reflow-past-50% deep dive" below |
| Sidebar middle reflows on collapse | both collapsed shrink to headers only | `app_shell_spec.rb` "shrinks both sections to header-row height only..." | ✅ COMPLIANT |
| Sidebar middle reflows on collapse | overflowing content scrolls internally | `app_shell_spec.rb` "scrolls NOTAS internally (not the page)..." | ✅ COMPLIANT (`scrollHeight > clientHeight`, TABLEROS still visible) |
| Main panel empty state | no note/board selected | `notes_spec.rb` "renders the centered main-panel empty state" | ✅ COMPLIANT |

**Compliance summary**: 9/9 scenarios compliant (all covering tests exist and pass at runtime).

### Reflow-past-50% deep dive (highest-risk item, independently re-verified)

This is the item the user explicitly flagged as high-risk given the earlier rejection of a static `max-height:50%`/flex-grow approach. Verified two ways, not just by reading the apply report's claim:

1. **CSS genuinely implements `:has()` template-swap, not a static cap.** `app/assets/stylesheets/sidebar.css:40-74` — `.sidebar-middle` is `display:grid; grid-template-rows: 1fr 1fr` by default (both `1fr`, i.e. content-independent 50/50), and three `:has()` selectors swap the *row template itself* (not a max-height) when a sibling gains `.collapsed`:
   - `:has(.notas.collapsed):not(:has(.tableros.collapsed))` → `grid-template-rows: auto 1fr` (NOTAS row shrinks to `auto` = its header's intrinsic height; TABLEROS's `1fr` now claims **100% of the remaining space**, not a capped 50%).
   - Symmetric rule for the reverse case, and a third rule for both collapsed (`auto auto`).
   This is structurally different from `max-height: 50%` (a per-element cap that can never let a sibling exceed 50%) or flex-grow-only (would need JS to recompute after a sibling's DOM removal) — the CSS itself matches design.md's rejected-alternatives table (`design.md` Architecture Decision #4: "flex-grow, JS height recalc" explicitly rejected).
2. **The system spec exercises growth past the baseline, not just a smoke check.** `spec/system/app_shell_spec.rb:42-50` — captures `baseline_tableros_height` while both sections are expanded (i.e., TABLEROS's height when it holds exactly 50%), then collapses NOTAS, then asserts `height_of('.sidebar-section.tableros')` `to be > baseline_tableros_height`. A static `max-height:50%` implementation would produce `baseline_tableros_height == post-collapse height` (both capped at the same 50% ceiling) — this assertion would **fail** under that broken implementation, which is exactly what makes it a real regression-catching test, not a cosmetic one. Independently confirmed by reading the assertion logic; did not need to hand-roll a broken CSS variant to prove this because the assertion's structure (baseline-vs-after comparison using `>`, not `to eq(50%-of-viewport)`) is unambiguous — an assertion of `> baseline` where baseline is itself already the 50% value is definitionally a "past 50%" check, not a "still capped at 50%" check.

**Conclusion**: this is a genuine implementation of the reflow-past-50% requirement, not a visually-similar static layout. No CRITICAL or WARNING here.

## Correctness (Static Evidence)

| Requirement | Status | Notes |
|---|---|---|
| Task 2.1–2.4 (route/controller/views) | ✅ Implemented | `root to: "notes#index"`, `NotesController#index` (empty action, sidebar data via concern), `notes/index.html.erb` empty state, `shared/_sidebar`, `folders/_folder`, `notes/_note`, `shared/_tableros_placeholder` all present and match design.md's described partials |
| Task 2.5 (sidebar grid CSS) | ✅ Implemented | `sidebar.css`'s 6 core rules (lines 40-74) are byte-identical in structure to design.md's "Sidebar grid CSS (real rules)" block (lines 96-104) |
| Task 2.6 (collapse controller) | ✅ Implemented | `collapse_controller.js` toggles `.collapsed` + swaps chevron via `.hidden`, same pattern as existing `theme_controller.js`. No manual registration needed — confirmed `config/importmap.rb`/`controllers/index.js` already auto-register all `*_controller.js` via `pin_all_from`/`eagerLoadControllersFrom` (spot-checked, not just trusted) |
| Task 2.7 (system spec) | ✅ Implemented | 5 examples, real Selenium browser, real box-height assertions — see reflow deep dive above |

## Coherence (Design)

| Decision | Followed? | Notes |
|---|---|---|
| #4 Sidebar reflow via CSS Grid `:has()`, not flex-grow/JS | ✅ Yes | Verified above |
| Sidebar grid CSS "real rules" (design.md lines 96-104) | ✅ Yes, verbatim | `sidebar.css` matches exactly |
| Work-Unit Boundary: WU2 = shell only, depends WU1 | ✅ Yes | Diff vs PR1 tip (`b48075a`) touches only app-shell files; `app/models/*` (Folder/Note/Block/Blocks::Content) diff-empty between PR1 tip and PR2 HEAD, confirmed via `git diff --stat` |
| `root to: "notes#index"` replaces `home#index` | ✅ Yes | `home_controller.rb`/`home/index.html.erb` deleted, `routes.rb` updated, matches design.md's Migration/Rollout note |

## Known-Deviation Review

| # | Deviation | Verdict |
|---|---|---|
| 1 | TABLEROS uses `collapse` controller (design.md prose said "no controller") | **Reasonable, not a red flag.** `specs/app-shell/spec.md` Requirement "Sections are independently collapsible" explicitly requires both NOTAS and TABLEROS to expose a working chevron toggle — this is a hard spec requirement that overrides ambiguous design prose. The literal reading ("no Stimulus controller") would make TABLEROS's chevron non-functional and directly violate the spec + task 2.7's independent-toggle test. The "no BoardsController" reading is the only one consistent with the spec; correctly resolved. |
| 2 | `.app-shell` uses `height: 100vh` not `min-height` | **Reasonable, and correctly documented as a real bug fix, not scope creep.** Confirmed via the CSS comment (`sidebar.css:18-22`) and apply-progress's TDD evidence table: the system spec's "scrolls NOTAS internally" example genuinely failed first with `min-height` (grid grows to fit content, breaking the internal-scroll requirement), then passed after switching to `height`. This is required for the "scrolls within its own region, not the page" spec scenario to hold at all — not an unrelated change. |
| 3 | New `SidebarNavigable` concern mirrors `Themeable` | **Reasonable.** Read `app/controllers/concerns/themeable.rb` directly — `SidebarNavigable` (`before_action` + `helper_method`, single private setter/getter pair) structurally matches it line-for-line in pattern. Legitimate application of an existing project convention, not a new pattern invented ad hoc. |
| 4 | "Log out" button relocated into sidebar user row | **Reasonable.** `spec/system/login_spec.rb` diff (+4/-0ish) confirms the logout flow was updated to target the new location, not deleted or weakened. Necessary consequence of replacing the root view; omitting it would have broken a passing, pre-existing spec. |
| 5 | `home_controller.rb`/`home/index.html.erb` removed, `notes#index` is root | **Reasonable, per explicit design.md instruction.** design.md's Migration/Rollout section says verbatim: "replaces the `home#index` placeholder root with `notes#index`." Not a deviation in substance — apply-progress mislabels this as a "deviation" but it is actually literal compliance with design.md. No concern. |
| 6 | Note rows render as plain text, not links | **Reasonable, explicitly deferred.** `notes#show` route does not exist until WU3; generating `note_path` now would raise a Rails routing error at render time. Correctly scoped out; `_note.html.erb`'s comment documents this explicitly. |

None of the 6 self-reported deviations are red flags. #5 is arguably not even a deviation (it's literal design.md compliance), and the apply-progress report should probably not have listed it as one — but this is a labeling nit, not a substance issue.

## Standing Conventions Re-Check

- **FactoryBot**: ✅ No `Model.create!`/`.new` + manual `.save!` patterns in `spec/requests/notes_spec.rb` or `spec/system/app_shell_spec.rb` — grepped, zero matches. All fixtures via `create(:folder, ...)`/`create(:note, ...)`/`create(:user, :confirmed, ...)`.
- **Bullet N+1 safety**: ✅ Independently re-verified, not trusted from the apply report. Temporarily stripped `.includes(:notes)` from `SidebarNavigable#set_sidebar_folders`, re-ran the specific N+1 spec (`spec/requests/notes_spec.rb` "does not N+1 query notes across multiple folders") — it genuinely failed with `Bullet::Notification::UnoptimizedQueryError` ("USE eager loading detected"). Reverted via `git checkout --`, re-confirmed green. The test is not vacuous — it required 2 folders with notes to trigger the N+1 (matches the fixture setup: `folder` + `other_folder`, each with a note).
- **Scope discipline**: ✅ `git diff --stat b48075a..HEAD` shows only app-shell-relevant files (routes, notes_controller, sidebar_navigable concern, layout, sidebar/folder/note/tableros partials, sidebar.css, collapse_controller.js, icon partials, 2 new spec files, login_spec.rb update, tasks.md). Zero `app/models/*` changes (Folder/Note/Block/Blocks::Content diff-empty between PR1 tip and PR2 HEAD — confirmed directly, not inferred). No `folders_controller.rb`/`blocks_controller.rb`, no `app/views/blocks/` directory exists yet. PR3/4/5 scope (note editor content, block CRUD, folder/note CRUD) is untouched.

## TDD Compliance

| Check | Result | Details |
|---|---|---|
| TDD Evidence reported | ✅ | Full TDD Cycle Evidence table present in apply-progress for all 7 tasks + the N+1 regression spec |
| All tasks have tests | ✅ | 7/7 |
| RED confirmed (tests exist) | ✅ | `spec/requests/notes_spec.rb`, `spec/system/app_shell_spec.rb` both exist, contain the claimed examples |
| GREEN confirmed (tests pass) | ✅ | 147/147 on fresh independent execution |
| Triangulation adequate | ✅ | 2.7 has 5 distinct scenarios (50/50, past-50%, both-collapsed, independent-toggle, internal-scroll); 2.3 has 3 distinct assertions (tree render, collapsed-by-default, N+1 guard) |
| Safety Net for modified files | ✅ | `application_controller.rb`, `layouts/application.html.erb`, `routes.rb` modifications ran against the pre-existing 136-test baseline before/alongside new tests, per apply-progress's evidence table |

**TDD Compliance**: 6/6 checks passed

## Assertion Quality Audit

Scanned `spec/requests/notes_spec.rb` and `spec/system/app_shell_spec.rb` for banned patterns (tautologies, ghost loops, smoke-only, implementation-detail coupling, ratio issues):

- No tautologies, no ghost loops, no assertions skipped due to empty collections.
- One boundary case reviewed: `expect { get root_path }.not_to raise_error` (N+1 test) is a "no exception" assertion, which is normally weak — but independently confirmed above (Assertion Quality note) that it DOES exercise production code and DOES fail under regression (Bullet raises), so it is not vacuous. Not flagged.
- `expect(response.body).to include(...)` string-matching assertions (`notes_spec.rb`) are borderline implementation-detail coupling (matching on CSS class names like `sidebar-section notas`) but these are the only practical way to assert server-rendered markup structure in a request spec without a full DOM parser, and each assertion pairs a structural check with real content (folder/note names, placeholder text) — not flagged as a violation, consistent with how PR1's spec.md scenarios are also written as observable-output assertions.

**Assertion quality**: ✅ All assertions verify real behavior. 0 CRITICAL, 0 WARNING.

## Issues

### CRITICAL
None.

### WARNING
None.

### SUGGESTION
1. Apply-progress's deviation #5 ("home_controller.rb removed, replaced by notes#index") is mislabeled as a "deviation from design" when it is actually literal compliance with design.md's explicit Migration/Rollout instruction. Cosmetic labeling nit in the apply-progress artifact only — no code/spec impact, no action required.

## Verdict

**PASS.** 7/7 Phase 2 tasks complete and genuinely implemented (not just checked off). 147/147 tests green on independent fresh execution (one unrelated flaky chromedriver crash in an untouched auth spec, confirmed non-reproducing on rerun). Rubocop clean (81 files, 0 offenses). The highest-risk item — CSS Grid `:has()` reflow past 50% on sibling collapse — is a genuine implementation (verified against the rejected static-cap/flex-grow alternatives in design.md) with a system spec that would fail under a broken static-cap implementation, not a vacuous smoke check. The N+1 regression guard is real, independently reproduced by temporarily breaking eager loading. Scope discipline holds: zero note-editor/block-CRUD/folder-CRUD files touched. All 6 self-reported deviations are reasonable engineering judgment calls, correctly justified against spec.md/design.md, with zero red flags.

**PR2 (WU2 app-shell) is safe to consider closed. Proceed to PR3 (WU3 note-editor read-only), based off `sdd/notes-core-02-app-shell`.**
