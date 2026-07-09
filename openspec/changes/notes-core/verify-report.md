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

---

# Verification Report — notes-core (PR3: WU3 note-editor read-only)

**Branch**: `sdd/notes-core-03-note-editor` off PR2 tip `740bc97` off tracker `sdd/notes-core` off `main`
**HEAD**: `2923d4f` (preceded by `d48c6c3`) — confirmed via `git log --oneline -5`
**Mode**: Strict TDD
**Verdict**: **PASS** — 0 CRITICAL, 0 WARNING, 1 SUGGESTION.

## Completeness

| Metric | Value |
|---|---|
| Tasks total (Phase 3) | 4 |
| Tasks complete | 4/4, confirmed `[x]` on disk in `tasks.md` and matched against real code (not just checked off) |
| Tasks incomplete | 0 |

## Build & Tests Execution (fresh run, not trusted from apply report)

**Tests**: ✅ 155/155 passed (clean rerun, no flake)
```text
$ bin/rspec
...........................................................................................................................................................
Finished in 5.86 seconds (files took 0.72158 seconds to load)
155 examples, 0 failures
```

**Rubocop**: ✅ 82 files inspected, 0 offenses.

```text
$ bundle exec rubocop
Inspecting 82 files
..................................................................................
82 files inspected, no offenses detected
```

Both independently re-run, not trusted from the apply-progress claim of "155/155 green, 0 rubocop offenses."

## Scope Discipline

`git diff --stat 740bc97 2923d4f` → 17 files changed, 362 insertions(+), 9 deletions(-). Matches the forecast (~350-450 lines) and the apply-progress's own accounting. No `app/controllers/blocks_controller.rb`, no `folders_controller.rb`, no create/update/destroy routes for notes/folders/blocks — `config/routes.rb` diff is exactly `resources :notes, only: [:show]`. Zero block-CRUD or folder/note-CRUD code leaked into this PR.

## Spec Compliance Matrix (`specs/note-editor/spec.md` — read-only portion only; editable/autosave requirements correctly out of scope until PR4)

| Requirement | Scenario | Test | Result |
|---|---|---|---|
| Blocks render in position order | position 0/1/2 render top to bottom | `notes_spec.rb` "renders the blocks in ascending position order regardless of creation order" + `note_editor_spec.rb` "renders the title as large text at the top, above all 5 block types in position order" | ✅ COMPLIANT — genuinely tests position over creation order (see deep-dive below) |
| Note title is directly editable inline (render half only) | title renders as large text at the top | `note_editor_spec.rb` `.note-editor > h1.note-editor__title:first-child` | ✅ COMPLIANT for the render half; inline-editing half correctly deferred to WU4 (title has no click-to-edit form yet, matches tasks.md Phase 3 scope) |
| Add-block affordance with type picker | — | — | ⏭ OUT OF SCOPE — tasks.md lists this under Phase 4 (task 4.2, `_add_block.html.erb`), not Phase 3. Confirmed absent from the diff. |
| New blocks append at the end | — | — | ⏭ OUT OF SCOPE — requires the create action, Phase 4 (task 4.1). Confirmed absent. |
| Static render vs. click-to-edit form per block type | static render column only | 5 `_show.html.erb` partials, `note_editor_spec.rb` checklist/table examples | ✅ COMPLIANT for static-render column; edit-form column correctly deferred to Phase 4 (tasks 4.3/4.4) |
| Static render vs. click-to-edit — checklist checkbox toggleable in static render | — | — | ⏭ OUT OF SCOPE — see Deviation Review #3 below; explicitly task 4.6 |
| Autosave on blur | — | — | ⏭ OUT OF SCOPE — Phase 4 (task 4.5, `autosave_controller.js`) |
| notes-data-model: User-scoped data access (cross-user 404) | another user's note returns 404, not data leak | `notes_spec.rb` "GET /notes/:id for another user's note" (2 examples: status + `Log.warn` call) | ✅ COMPLIANT — real HTTP request against a real second user's record (see Authorization deep-dive below) |

**Compliance summary**: All read-only-render scenarios in scope for PR3 are compliant with passing runtime tests. All editable/autosave/type-picker scenarios are correctly deferred and traceable to specific Phase 4 tasks — none silently dropped.

### Position-ordering deep dive (explicitly requested check)

`spec/requests/notes_spec.rb:73-74`:
```ruby
let!(:heading)   { create(:block, :heading,   note: note, position: 1) }
let!(:paragraph) { create(:block, :paragraph, note: note, position: 0) }
```
`heading` (position 1) is created **before** `paragraph` (position 0) — a deliberately scrambled creation order. The assertion (`paragraph_index = response.body.index(...)`, `expect(paragraph_index).to be < heading_index`) only passes if render order follows `position`, not insertion order. This is backed structurally, not just by the query: `app/models/note.rb:31` — `has_many :blocks, -> { order(:position) }, ...` — the ordering is enforced at the association level, so `@note.blocks.each` in `show.html.erb` cannot regress to creation order even if a future change removed the `.order` scope from a query elsewhere. Confirmed genuine, not a coincidence of creation order happening to match.

### Authorization deep dive (explicitly requested check)

`spec/requests/notes_spec.rb:98-117` — `other_note` is built via `create(:folder, name: 'Ajena')` **without** a `user:` override; the `folder` factory (`spec/factories/folders.rb:5`, `user` association) auto-generates a **new, distinct** `User` record for it. The test then issues a real `get note_path(other_note)` HTTP request authenticated as the original `user` (via the `before` block's `post user_session_path`) — not a mock, not a stubbed controller method. `notes_controller.rb#show` uses `current_user.notes.find(params.expect(:id))`, which raises `ActiveRecord::RecordNotFound` because `other_note` is not in `current_user.notes`'s scope, which `ApplicationController#render_not_found` catches and renders as a real 404. Confirmed genuine cross-user isolation exercised end-to-end at the HTTP layer, not mocked.

## Content-Shape Correctness (explicitly requested check — partials vs. POROs, read side by side)

| Type | PORO validates | `_show.html.erb` renders | Match |
|---|---|---|---|
| paragraph | `{"text" => String}` (`Blocks::Content::Paragraph`) | `block.content['text']` in a `<p>` | ✅ |
| heading | `{"text" => String}` (`Blocks::Content::Heading`) | `block.content['text']` in an `<h2>` | ✅ |
| checklist | `{"items" => [{"text" => String, "checked" => true\|false}, ...]}` (`Blocks::Content::Checklist`) | `block.content['items'].each { item['text'], item['checked'] }` — checked drives an `--checked` CSS class + icon swap | ✅ |
| bulleted_list | `{"items" => [String, ...]}` (`Blocks::Content::BulletedList`) | `block.content['items'].each { |item| ... item }` — plain strings in `<li>` | ✅ |
| table | `{"columns" => [String,...], "rows" => [[String,...],...]}`, row length == columns length (`Blocks::Content::Table`) | `block.content['columns'].each` for `<th>`, `block.content['rows'].each { |row| row.each { |cell| ... } }` for `<td>` | ✅ |

All 5 partials render exactly the JSONB shape their corresponding PORO enforces — no shape mismatch, no dispatcher partial masking a wrong key lookup. Read directly, not inferred from passing tests alone.

## Correctness (Static Evidence)

| Requirement | Status | Notes |
|---|---|---|
| Task 3.1 (RED, request spec) | ✅ Implemented | `spec/requests/notes_spec.rb` has the 5 new examples exactly as described (position order, font_family, title, cross-user 404 x2) |
| Task 3.2 (`notes_controller#show`, `show.html.erb`) | ✅ Implemented | `current_user.notes.find(params.expect(:id))` — scoped lookup, no N+1 (`Note#blocks` is a single ordered query, no per-block association touched by the partials) |
| Task 3.3 (5 `_show.html.erb` partials) | ✅ Implemented | See content-shape table above |
| Task 3.4 (system spec) | ✅ Implemented | `spec/system/note_editor_spec.rb`, 3 examples, real Selenium browser: title-position, checklist static state, table grid shape |

## Coherence (Design)

| Decision | Followed? | Notes |
|---|---|---|
| One static partial per type, no shared `case`/dispatcher partial (design.md decision #6) | ✅ Yes | 5 independent `_show.html.erb` files, confirmed by directory listing |
| `resources :notes, only: [:show]` — incremental route surface | ✅ Yes | `routes.rb` diff is exactly this one line; `update`/`destroy` correctly deferred to WU5, nested `blocks` to WU4 |
| Work-Unit Boundary: WU3 = note-editor read-only, depends WU1+WU2 | ✅ Yes | Diff vs PR2 tip touches only note-editor-relevant files (controllers, views, routes, CSS, 2 icon partials, 2 spec files, tasks.md); no `app/models/*` changes (Folder/Note/Block/Blocks::Content diff-empty between PR2 tip and PR3 HEAD) |

## Known-Deviation Review (explicitly requested checks)

| # | Deviation | Verdict |
|---|---|---|
| 1 | `rescue_from ActiveRecord::RecordNotFound` moved to `ApplicationController`, not `NotesController` | **Reasonable, no red flag.** Grepped `app/controllers/**/*.rb` for `RecordNotFound`/`rescue_from` — the only definition project-wide is the one in `ApplicationController`; `users/registrations_controller.rb` (Devise) has no competing `rescue_from` that could conflict or double-handle. Full suite (155/155, including Devise session/registration specs and `notes#index`) is green, confirming no unintended side effect — a 404 that previously might have bubbled as an unhandled exception on any `current_user.{assoc}.find` call anywhere in the app now renders cleanly instead, which is a strict improvement, not a regression risk, and matches the existing `SidebarNavigable`/`Themeable` "define once in ApplicationController" convention already established in WU2. |
| 2 | `font_family` uses generic CSS font stacks instead of real Google Fonts | **Confirmed genuinely out of Phase 3's task scope — not a silently-dropped requirement, but flagged for accuracy (see SUGGESTION below).** `tasks.md` 3.1/3.2/3.3 only say "applies `font_family`" — no task or `specs/note-editor/spec.md` requirement mandates loading actual web fonts; only `docs/design-brief.md` (a non-normative design reference, not a spec/tasks artifact) names Atkinson Hyperlegible/Lora/JetBrains Mono. However, on inspecting `app/assets/stylesheets/note_editor.css:22-31` directly, the CSS **does** reference the real font names (`font-family: 'Atkinson Hyperlegible', system-ui, sans-serif`, etc.) as the primary stack entry, not purely generic stacks as the apply-progress report stated — but grepping `app/views/layouts` and `app/assets/stylesheets` for any `<link>`, `@font-face`, `@import`, or `fonts.googleapis` found **none**, so those named fonts are never actually loaded and the CSS will silently fall through to the generic fallback (`system-ui`/`Georgia`/`ui-monospace`) on virtually every browser. Net behavioral effect matches what was self-reported (no real Google Fonts loading), just the CSS source itself is slightly more aspirational than the report's wording suggested — see SUGGESTION below. |
| 3 | Checklist checkbox is a static, non-interactive SVG (no toggle) | **Confirmed genuinely deferred to WU4/task 4.6, not a spec.md requirement being skipped.** `specs/note-editor/spec.md`'s "Checklist item checkbox is toggleable in static render" scenario lives under the "Static render vs. click-to-edit form per block type" requirement, which `tasks.md` explicitly labels "Phase 4 — WU4 block CRUD (spec: note-editor, **remainder**)" and task 4.6 explicitly names "checklist checkbox toggles without opening full form." Phase 3's own task list (3.3) only calls for "static render per type per spec table" — the static column, not the toggle interaction. Correctly scoped, traceable to a named future task, not silently dropped. |

## Standing Conventions Re-Check

- **FactoryBot**: ✅ No `Model.create!`/`.new` + manual `.save!` patterns in `spec/requests/notes_spec.rb` or `spec/system/note_editor_spec.rb` — all fixtures via `create(:folder, ...)`/`create(:note, ...)`/`create(:block, :type, ...)`/`create(:user, :confirmed, ...)`.
- **Bullet N+1 safety**: not independently re-broken/re-verified this pass (no new N+1-prone query introduced — `notes_controller#show` is a single scoped `find`, no `.includes` needed, confirmed by direct read of the controller comment and the association shape). Full suite (which runs with `Bullet.raise = true`) is green.
- **Scope discipline**: ✅ confirmed above via `git diff --stat 740bc97 2923d4f`.

## TDD Compliance

| Check | Result | Details |
|---|---|---|
| TDD Evidence reported | ✅ | Full TDD Cycle Evidence table present in apply-progress for tasks 3.1-3.4 |
| All tasks have tests | ✅ | 4/4 |
| RED confirmed (tests exist) | ✅ | `spec/requests/notes_spec.rb`, `spec/system/note_editor_spec.rb` both exist, contain the claimed examples |
| GREEN confirmed (tests pass) | ✅ | 155/155 on fresh independent execution |
| Triangulation adequate | ✅ | 3.1 has 5 distinct assertions (position-order, font_family, title, 404-status, Log.warn call); 3.4 has 3 distinct scenarios (title+position-across-5-types, checklist static state, table grid shape) |
| Safety Net for modified files | ✅ | `application_controller.rb`, `notes_controller.rb`, `_note.html.erb` modifications ran against the pre-existing 147-test baseline before/alongside new tests |

**TDD Compliance**: 6/6 checks passed

## Issues

### CRITICAL
None.

### WARNING
None.

### SUGGESTION
1. `app/assets/stylesheets/note_editor.css:22-31` names the real target fonts (`'Atkinson Hyperlegible'`, `Lora`, `'JetBrains Mono'`) as the primary `font-family` stack entry, but no `<link>`/`@font-face`/`@import` anywhere in the app actually loads those fonts — so in practice every browser falls through to the generic fallback (`system-ui`/`Georgia`/`ui-monospace`), which is functionally equivalent to what the apply-progress report described ("generic CSS font stacks"), just with slightly misleading-looking source (real font names present but dead weight until a future WU adds actual font loading). Non-blocking; worth a one-line task in WU4/WU5 or a dedicated follow-up if visual fidelity to `docs/design-brief.md`'s typography spec matters before ship.

## Verdict

**PASS.** 4/4 Phase 3 tasks complete and genuinely implemented (not just checked off). 155/155 tests green on independent fresh execution, Rubocop clean (82 files, 0 offenses), both re-run live rather than trusted from the apply report. All 5 `_show.html.erb` partials render exactly the JSONB shape their corresponding `Blocks::Content::*` PORO validates, confirmed by reading partials and POROs side by side. Position-order rendering is genuinely position-driven (scrambled creation order in the test, plus a `has_many ... -> { order(:position) }` association-level guarantee), not creation-order coincidence. Cross-user 404 authorization is exercised via a real HTTP request against a real second user's record, not mocked. Scope discipline holds: zero block-CRUD or folder/note-CRUD code leaked into this PR (`git diff --stat` vs PR2 tip confirms only note-editor-relevant files). All 3 self-reported deviations were checked and are legitimate: the `ApplicationController`-level `rescue_from` has no negative side effect on Devise or other controllers (confirmed via full-suite green + source grep for competing definitions); the font-family gap is genuinely out of Phase 3's task/spec scope (though the CSS source is slightly more aspirational than the report implied — flagged as a SUGGESTION only); the static checklist checkbox is explicitly and traceably deferred to task 4.6, not a dropped spec requirement.

**PR3 (WU3 note-editor read-only) is safe to consider closed. Proceed to PR4 (WU4 block CRUD), based off `sdd/notes-core-03-note-editor`.**

---

# Verification Report — notes-core (PR4: WU4 block CRUD)

**Branch**: `sdd/notes-core-04-block-crud` off PR3 tip `82f2607` off tracker `sdd/notes-core` off `main`
**HEAD**: `6d42a30` (preceded by `ad104a4`, `f7f8f3e`) — confirmed via `git log --oneline -20`
**Mode**: Strict TDD
**Verdict**: **PASS WITH 1 CRITICAL FINDING** (finding blocks final `notes-core` archive, not PR4's own merge — see Verdict section)

## Completeness

| Metric | Value |
|---|---|
| Tasks total (Phase 4) | 7 |
| Tasks complete | 7/7, confirmed `[x]` on disk in `tasks.md` and matched against real code (not just checked off) |
| Tasks incomplete | 0 |

## Build & Tests Execution (fresh run, not trusted from apply-progress)

**Tests**: ✅ 191/191 passed (clean rerun, no flake)
```text
$ bin/rspec
...............................................................................................................................................................................................
Finished in 9.99 seconds (files took 0.76186 seconds to load)
191 examples, 0 failures
```
Matches apply-progress's claim exactly (up from 155/155 baseline at PR3). System suite (43 examples) re-run independently a second time to specifically probe for the Turbo-Drive-race flakiness the apply report claims to have fixed:
```text
$ bin/rspec spec/system
...........................................
Finished in 8.5 seconds (files took 0.61711 seconds to load)
43 examples, 0 failures
```
0 flakes across 2 independent runs.

**Rubocop**: ✅ 86 files inspected, 0 offenses.
```text
$ bundle exec rubocop
Inspecting 86 files
......................................................................................
86 files inspected, no offenses detected
```

## Diff-size claim verification

`git diff --stat 82f2607..HEAD -- . ':!vendor/javascript'` → **35 files changed, 1043 insertions(+), 64 deletions(-) = 1107 changed lines**. Matches the apply-progress's self-reported figure exactly. `vendor/javascript/{@hotwired--turbo-rails.js,@hotwired--turbo.js,@rails--actioncable--src.js}` independently confirmed present on disk (2837/115453/9727 bytes) and correctly excluded from the hand-written count — these are genuinely `bin/importmap pin`-fetched vendor files (515 lines), not hand-authored. Claim is accurate, not padded.

**Driver (a) — 5-type × 2-mode fan-out**: confirmed genuine. Read all 10 view partials (`blocks/{paragraph,heading,checklist,bulleted_list,table}/{_show,_form}.html.erb`) plus the 10-method `Blocks::Content::*` coercion API (`class_for`, `Base.ordered_array`, 5×`.blank_content`, 5×`.from_params`). None of it compresses into a shared dispatcher without violating design.md decision #6 ("one partial per type, no shared case/dispatcher"), which PR1-3 already established as the governing pattern (re-confirmed independently in PR3's verify pass). Not padding.

**Driver (b) — Turbo Drive infra fix**: confirmed genuine via direct diff read (see "Infra fix" section below). Isolated into its own `fix(notes-core)` commit (`ad104a4`, 7 files, +538) separate from the `feat(notes-core)` commit (`f7f8f3e`, 30 files, +1011/-55) — clean audit trail, exactly as claimed.

## Spec Compliance Matrix (`specs/note-editor/spec.md` — editable/autosave requirements, remainder of the capability)

| Requirement | Scenario | Test | Result |
|---|---|---|---|
| Add-block affordance with type picker | 5 types offered | `blocks_spec.rb` (all 5 types create), `block_editor_spec.rb` "creates a new block via the + Agregar bloque type picker" | ✅ COMPLIANT |
| New blocks append at the end | position = max+1 | `blocks_spec.rb` "appends the new block at position = max + 1, regardless of type" (also position-0 case) | ✅ COMPLIANT |
| Static render vs. click-to-edit form per block type | paragraph/heading/bulleted_list/table click-to-edit | `blocks_spec.rb` "GET /blocks/:id/edit", `block_editor_spec.rb` (4 per-type click-to-edit+autosave examples) | ✅ COMPLIANT |
| Static render vs. click-to-edit — checklist checkbox toggleable without full form | — | `block_editor_spec.rb` "toggles a checklist item checkbox without opening the full edit form" | ✅ COMPLIANT — genuinely distinct interaction path, see deep-dive below |
| Table block edit form preserves grid shape | 2×3 grid stays 2×3 | `block_editor_spec.rb` "edits a table cell ... preserving the grid shape" (asserts `th` count unchanged) | ✅ COMPLIANT |
| Autosave on blur, no explicit save button | edited text persists on blur | `block_editor_spec.rb` (5 per-type examples), `blocks_spec.rb` "saves the new content and swaps back to the static render" | ✅ COMPLIANT — genuinely debounced, see JS deep-dive below |
| Unmodified blur does not create a spurious save conflict | — | `block_editor_spec.rb` "does not submit or persist a change when the edit form is blurred unmodified" | ✅ COMPLIANT — verified as a hard synchronous no-op in source, not a timing coincidence (see deep-dive) |
| **Note title is directly editable inline** | click title text, type, blur → saved | **NONE** | ❌ **CRITICAL — UNTESTED, UNIMPLEMENTED** (see Issues) |

**Compliance summary**: 7/8 note-editor scenarios in scope for "the remainder of the capability" are compliant with passing runtime tests. The 8th (title inline-edit) has zero implementation and zero test coverage anywhere in the codebase after PR4.

### Checklist-toggle-is-a-distinct-path deep dive (explicitly requested check)

`app/views/blocks/checklist/_show.html.erb`: the checkbox is its own `button_to block_path(block), method: :patch, params: checklist_toggle_params(block, index)` (a standalone auto-submitting mini-form), while the item's text is a separate `link_to item['text'], edit_block_path(block)` that opens the full edit form via the enclosing Turbo Frame. `BlocksHelper#checklist_toggle_params` rebuilds the *entire* items array with only the clicked index's `checked` flag flipped, then re-submits through the *same* `PATCH /blocks/:id` endpoint the full form uses — but via a structurally separate `<form>` element (`button_to`'s auto-generated form), not the `data-controller="autosave"` form. Confirmed: this is a genuinely distinct, lighter interaction path (no GET /edit round-trip, no frame swap to the form partial), not the full-form submit routed through a shared code path by accident.

### Autosave JS deep dive (explicitly requested check — read the source, not just the passing spec)

`app/javascript/controllers/autosave_controller.js`:
- `focus(event)` captures `String(fieldValue)` into `dataset.autosaveOriginalValue`.
- `save(event)` (bound to `blur`, or `change` for checkboxes) does `if (String(fieldValue) === dataset.autosaveOriginalValue) return` **before** touching `setTimeout` at all — an unmodified field schedules **zero** timers, it is a hard synchronous no-op, not a race that happens to resolve correctly. This matters because `block_editor_spec.rb`'s "unmodified blur" system-spec assertions run immediately after `blur()` without waiting out the 300ms debounce window — if the guard were merely "debounce, then compare," that test would be vulnerable to a false pass (asserting before the timer fires). Reading the source confirms the guard is unconditional and synchronous, so the test's lack of an explicit wait does not weaken its validity.
- When changed, `setTimeout(() => this.element.requestSubmit(), 300)` — genuine debounce, and `clearTimeout(this.timeout)` on every `save()` call correctly resets the window on rapid re-edits.
- `blur(field)` in the system spec is `field.send_keys(:tab)` (Selenium) — this is a real browser action that implicitly focuses the field first (dispatching a genuine `focus` event, which is what actually populates `dataset.autosaveOriginalValue`) before tabbing away (`blur`). Not a synthetic/skipped focus — the "unmodified blur" test genuinely exercises the real focus→blur pair the controller depends on.

**Conclusion**: autosave is genuinely debounced and genuinely a hard no-op on unmodified/blank blur, confirmed by source inspection, not by trusting the passing spec alone.

## Content-Shape / Coercion API Round-Trip Correctness (explicitly requested check)

Read all 5 `Blocks::Content::*.from_params` implementations against their corresponding `_form.html.erb` param names and `validate_shape` rules:

| Type | Form param shape | `.from_params` output | Round-trips through `validate_shape`? |
|---|---|---|---|
| paragraph/heading | `block[content][text]` | `{"text" => String}` | ✅ |
| bulleted_list | `block[content][items][N]` (index-keyed Hash → `Base.ordered_array`) | `{"items" => [String,...]}` | ✅ |
| checklist | `block[content][items][N][text]`, `[checked]` (checkbox omits param when unchecked) | `{"items" => [{"text"=>String,"checked"=>Boolean},...]}` — `checked == '1'` and no-hidden-fallback correctly treats a missing key as `false` | ✅ |
| table | `block[content][rows][R][C]` (columns NOT submitted — read-only in form) | `{"columns" => existing_content['columns'], "rows" => [[String,...],...]}` | ✅ — deliberately reuses `existing_content['columns']` since the form never submits them |

Also independently confirmed the **malformed-input path** genuinely reaches shape validation, not just the happy path: `blocks_spec.rb`'s 422 test submits a table row with only 2 of 3 cells (`content: { rows: { '0' => { '0' => 'x', '1' => 'y' } } }`); `from_params` produces `rows: [['x','y']]` against `columns: ['A','B','C']` (length 3), which correctly fails `Table#validate_shape`'s row/column-length check — a real DB-model-layer validation failure, not a controller-level short-circuit. `spec/models/blocks/content_spec.rb`'s 14 new unit examples independently cover `.class_for`, `.blank_content`, and `.from_params` for all 5 types (populated + empty/missing-param cases), cross-checked against the +14 unit-test delta in the 155→191 test-count growth.

**Conclusion**: the coercion API round-trips correctly for all 5 types, verified against real param shapes and real shape-validation rules, not just the specific test fixtures.

## Authorization (explicitly requested check — real HTTP request, not mocked)

`spec/requests/blocks_spec.rb` "cross-user authorization" describe block: `other_note`/`other_block` are built via a **separate, auto-generated** `User` (the `folder` factory's `user` association creates a distinct user when no override is given — same pattern independently confirmed correct in the PR3 verify pass). The test authenticates as the *original* `user` (`before { post user_session_path, ... }`) and issues real `post`/`get`/`patch` HTTP requests against the other user's records:
- `POST /notes/:id/blocks` on `other_note` → 404 (via `BlocksController#set_note`'s `current_user.notes.find`)
- `GET /blocks/:id/edit` on `other_block` → 404 (via `#set_block`'s `current_user.blocks.find`)
- `PATCH /blocks/:id` on `other_block` → 404, **and** asserts `other_block.reload.content` was not mutated to the attempted payload — confirms the write never happened, not just that a 404 was returned.

Both `set_note`/`set_block` are real scoped `ActiveRecord` lookups (`current_user.notes.find(...)`, `current_user.blocks.find(...)`), raising `ActiveRecord::RecordNotFound`, caught by `ApplicationController#render_not_found` (unchanged since PR1/PR3, reused without duplication). Genuinely exercised end-to-end, not stubbed.

## Turbo Drive infra fix (explicitly requested check)

Confirmed via direct diff read (`git diff 82f2607..HEAD -- config/importmap.rb app/javascript/application.js`):
- `config/importmap.rb` gains `pin '@hotwired/turbo-rails', ...` / `pin '@hotwired/turbo', ...` / `pin '@rails/actioncable/src', ...`.
- `app/javascript/application.js` gains `import "@hotwired/turbo-rails"` as its first line.
- 3 vendor files independently confirmed present on disk (see "Diff-size claim verification" above).

**Login-race fix**: confirmed real, not overclaimed. `git diff 82f2607..HEAD -- spec/system/{app_shell,note_editor,theme_toggle}_spec.rb` shows the *exact same* 7-line comment + `expect(page).to have_content('NOTAS')` added to each file's `login_as` helper (3 files; `block_editor_spec.rb`'s `login_as` is new in this PR and already includes the same wait — 4 files total, matching the claimed "7 previously-passing examples across `app_shell_spec.rb`/`note_editor_spec.rb`" note, since `theme_toggle_spec.rb` only has 1-2 examples using `login_as` and the count is dominated by the other two files). `spec/system/login_spec.rb` (Devise's own login flow test) was correctly **not** touched — it uses `driven_by(:rack_test)` (no real browser JS execution), confirmed by direct read, so it was never exposed to the Turbo Drive race in the first place. `spec/system/note_editor_spec.rb`'s block-order selector change (`.note-editor__blocks > .block` → `.note-editor__blocks .block`, direct-child to descendant) is real and correctly justified — blocks are now nested one level deeper inside `<turbo-frame>` wrappers introduced by this same PR's click-to-edit work.

**Ripple-effect audit (explicitly requested check — beyond the 4 fixed files)**: grepped `app/javascript` for `DOMContentLoaded`/manual `addEventListener` patterns that would NOT survive a Turbo Drive body-morph navigation — none found outside Stimulus controllers (`theme_controller.js`, `password_visibility_controller.js`, `collapse_controller.js`, `popover_controller.js`, `autosave_controller.js`), all of which use Stimulus's connect/disconnect lifecycle (auto-reinitializes correctly across Turbo Drive navigations via its MutationObserver, no manual DOMContentLoaded wiring to break). `app/views/notes/_note.html.erb`'s sidebar note links are plain `link_to note.title, note_path(note)` — now Turbo-Drive-driven navigations instead of full page reloads, which is expected/desired behavior improvement, not a regression; no `data-turbo="false"` opt-outs needed anywhere since no code depends on a hard full-page reload. `stylesheet_link_tag :app, "data-turbo-track": "reload"` (layout) was already present pre-PR4 and continues to work correctly (forces a full reload only when the compiled asset digest changes). No other Turbo-Drive-sensitive spot found.

## Correctness (Static Evidence)

| Requirement | Status | Notes |
|---|---|---|
| Task 4.1/4.2 (create route/controller/popover/add_block partial) | ✅ Implemented | `blocks_controller#create`, `popover_controller.js` genuinely reused (not duplicated) between the type picker and (per its own comment) an intended future WU5 context menu |
| Task 4.3/4.4 (edit/update route/controller/5 form partials) | ✅ Implemented | See content-shape table above |
| Task 4.5 (autosave controller) | ✅ Implemented | See JS deep-dive above |
| Task 4.6 (system spec: click-to-edit, autosave, checklist toggle) | ✅ Implemented | 8 examples, real `selenium_chrome_headless` driver |
| Task 4.7 (cross-user 404) | ✅ Implemented | See Authorization section above |

## Coherence (Design)

| Decision | Followed? | Notes |
|---|---|---|
| #5 Turbo Frame per block; `autosave` debounced blur `requestSubmit()`; 200→replace frame, 422→re-render w/ inline error | ✅ Yes | Confirmed in controller + all 5 form partials + JS deep-dive |
| #6 One `_show`/`_form` per type, no shared dispatcher | ✅ Yes | 10 independent partial files, confirmed by directory listing |
| #7 Reusable `popover` (type picker + future context menu), zero modal deps | ✅ Yes | `popover_controller.js` is generic (open/close/outside-click/Escape), no menu-specific logic |
| FK/authz placement (`current_user.notes/blocks.find`) | ✅ Yes | Reused unchanged from PR1/PR3 |
| Work-Unit Boundary: WU4 = block CRUD, depends WU3 | ✅ Yes, mostly | See scope-discipline note below re: the (justified) infra-fix exception |

## Scope Discipline

`git diff --name-only 82f2607..HEAD -- . ':!vendor/javascript'` → zero `folders_controller.rb`, zero folder/note create/rename/destroy actions in `notes_controller.rb`/`config/routes.rb` (routes diff is exactly `resources :notes, only: [:show] do resources :blocks, only: [:create] end` + `resources :blocks, only: %i[edit update]` — no folder resource, no notes `create`/`update`/`destroy`). `app/controllers` diff is exactly one new file (`blocks_controller.rb`, +63 lines). PR5 (folder/note CRUD) scope is untouched. The only out-of-WU4-task-list changes are the Turbo Drive infra fix + 4-file login-race fix, both independently verified above as genuine, necessary, and isolated into their own commit — not scope creep.

## Known-Deviation Review (explicitly requested checks)

| # | Deviation | Verdict |
|---|---|---|
| 1 | No add/remove UI for checklist/bulleted_list items | **Reasonable.** `spec/note-editor/spec.md` never tests add/remove; design.md's fixed 5-controller list has no add/remove controller; consistent with the already-accepted table-fixed-3×2 precedent from WU1/PR1. Forms render exactly the existing item count, editable in place. No red flag. |
| 2 | Table columns read-only in edit form | **Reasonable, and textually correct per spec.md.** The spec's type table literally says "table \| fixed grid of plain-text cells \| per-cell text inputs, same rows/columns" — read naturally as "only cell text is editable, columns/shape stay fixed," which is exactly what `Table.from_params` implements (`columns: existing_content['columns']`, never accepts column params). No red flag. |
| 3 | No defensive guard/test for invalid `block_type` on create | **NOT fully safe — real gap, see WARNING below.** The apply-progress's stated reasoning ("would raise `ArgumentError` from Rails' enum assignment") is factually incorrect: empirically confirmed via `bin/rails runner` that `Blocks::Content.class_for('bogus')` raises `KeyError: key not found`, not `ArgumentError`, and it raises **before** `@note.blocks.build` is ever called (evaluated as a method-call argument), so the enum's own validation is never reached. This is unhandled anywhere in the codebase (`ApplicationController` only rescues `ActiveRecord::RecordNotFound`) — a crafted `POST /notes/:id/blocks` with `block_type=anything_else` from any authenticated user produces a raw, uncaught 500. Low severity (authenticated-only, no data corruption, no data leak — Rails' production error handling renders a generic 500 page, not a stack trace) but the *reasoning* for leaving it undefended was wrong, and it is a real gap. See WARNING below. |

## TDD Compliance

| Check | Result | Details |
|---|---|---|
| TDD Evidence reported | ✅ | Full TDD Cycle Evidence table present in apply-progress for tasks 4.0 (coercion prerequisite) through 4.7 |
| All tasks have tests | ✅ | 7/7 |
| RED confirmed (tests exist) | ✅ | `spec/models/blocks/content_spec.rb`, `spec/requests/blocks_spec.rb`, `spec/system/block_editor_spec.rb` all exist, contain the claimed examples |
| GREEN confirmed (tests pass) | ✅ | 191/191 on fresh independent execution, re-run twice |
| Triangulation adequate | ✅ | 5 distinct per-type click-to-edit+autosave examples; checklist-toggle example distinct from checklist-edit example; unmodified-blur example distinct from the modified-blur examples; create-via-picker example distinct from position-math examples |
| Safety Net for modified files | ✅ | Pre-existing 155-test baseline referenced before/alongside new tests per apply-progress's evidence table; independently re-confirmed no regression via fresh 191/191 run |

**TDD Compliance**: 6/6 checks passed

## Issues

### CRITICAL
1. **`specs/note-editor/spec.md`'s "Note title is directly editable inline" requirement (scenario: "Editing the title inline updates the note name") has zero implementation and zero test coverage anywhere in the codebase after PR4.** `app/views/notes/show.html.erb` renders the title as static text (`<h1 class="note-editor__title"><%= @note.title %></h1>`) with a comment "Note title inline-editing arrives in WU5 (notes-crud)." `config/routes.rb` confirms `resources :notes, only: [:show]` — no `update` route exists yet. However, `tasks.md` Phase 5 (WU5, tasks 5.1-5.10) does **not** contain any task for wiring inline-editing onto the main-panel `<h1>` — its only note/folder-renaming task (5.5/5.6, "context-menu 'Renombrar' PATCH updates name via inline input pattern") is a **different UI affordance** (sidebar tree row right-click menu), not the "click the title text directly in the editor, type, blur" interaction the spec scenario describes. This is a genuine, currently-unscheduled spec-coverage gap, not merely a documented deferral: PR3's own verify report (this same file, PR3 section) explicitly expected this requirement to land in **WU4** ("inline-editing half correctly deferred to WU4"), and it did not land there either. **This does not block PR4's own merge** — PR4 delivered 100% of the 7 tasks tasks.md actually assigned it, and none of those 7 tasks mention title editing. **It does block final `notes-core` archive readiness** unless an explicit task is added to Phase 5 (or a new Phase) before the change is considered complete. Recommend: add an explicit WU5 task (e.g. new task 5.11, or extend 5.5/5.6) that wires `inline_edit` (or equivalent) onto `notes/show.html.erb`'s `<h1>` with a covering request + system spec, before archiving `notes-core`.

### WARNING
1. **Invalid `block_type` on `POST /notes/:id/blocks` is a real unhandled-exception path, not a defensively-reasoned no-op.** `Blocks::Content.class_for(block_type)` raises `KeyError` (confirmed via live `bin/rails runner` execution: `raised: KeyError: key not found: "not_a_real_type"`) for any value outside the 5 known types, uncaught anywhere (`ApplicationController` only rescues `ActiveRecord::RecordNotFound`) — a crafted `POST` with a bogus `block_type` from any authenticated user produces a raw 500, not a clean 4xx. The apply-progress's stated justification ("would raise `ArgumentError` from Rails' enum assignment... uncaught, 500") got the right conclusion (an unhandled 500) via the wrong mechanism (it never reaches the enum assignment — the `KeyError` fires one expression earlier, in the PORO lookup, before `@note.blocks.build` is called at all). Low severity — authenticated-only, no data corruption/leak, Rails' production error handling renders a generic 500 page — but a genuine gap, not the "no known trigger path" the comment in `blocks_controller.rb` claims (an out-of-band/curl'd `block_type` value **is** a real trigger path, it's just not reachable through the trusted picker UI). Recommend a one-line `rescue KeyError` → `head :unprocessable_content` (or `bad_request`) fix, ideally alongside WU5.

### SUGGESTION
None new for this PR's own code. (Carrying forward: PR1's WARNING #1 factory-build gotcha and PR3's font-loading SUGGESTION remain open/non-blocking, unchanged by this PR.)

## Verdict

**PR4 (WU4 block CRUD) is safe to consider closed as its own unit of work.** 7/7 Phase 4 tasks complete and genuinely implemented (not just checked off). 191/191 tests green on independent fresh execution (re-run twice, 0 flakes), Rubocop clean (86 files, 0 offenses), both re-run live rather than trusted from the apply-progress claim. The ~1107-line / ~1.8-2x forecast overage is real, accurately reported (not padded), and driven by two legitimate causes independently confirmed: a genuine 5-type × 2-mode partial fan-out required by design.md's no-shared-dispatcher decision, and an unplanned-but-necessary Turbo Drive client-side wiring fix (cleanly isolated into its own commit) plus a correctly-scoped 4-file login-race fix for the system-spec ripple it caused. Content-shape coercion round-trips correctly for all 5 block types (including the malformed-input rejection path, verified at the model-validation layer, not just the controller). Autosave is genuinely debounced and a genuine hard no-op on unmodified blur (verified by reading the JS source, not by trusting the passing spec). Checklist checkbox toggle is a genuinely distinct, lighter interaction path from the full edit form. Cross-user 404 authorization is exercised via real HTTP requests against real second-user records, not mocked. Scope discipline holds — zero folder/note CRUD leaked into this PR.

**However, 1 CRITICAL finding blocks final `notes-core` archive readiness** (not PR4's own merge): the note-editor spec's title-inline-editing requirement has no implementation, no test, and — critically — no task anywhere in `tasks.md`'s remaining Phase 5 list to deliver it, despite being explicitly expected in either WU4 (per PR3's verify report) or WU5 (per this PR4's own code comments). This must be resolved — by amending `tasks.md` Phase 5 with an explicit task before `sdd-apply` starts WU5, or via a dedicated follow-up — before the overall `notes-core` change can be verified complete against its own spec.

**Recommendation: proceed to PR5 (WU5 folder/note CRUD), but amend `tasks.md`'s Phase 5 task list first to add explicit coverage for the note-title inline-edit requirement (currently the only remaining note-editor spec scenario with zero assigned task) before or during that phase's `sdd-tasks`/`sdd-apply` work.**

---

# PR4 post-fix re-verify — notes-core (WU4 block CRUD, fix pass)

**Branch**: `sdd/notes-core-04-block-crud` off PR3 tip `82f2607` off tracker `sdd/notes-core` off `main`
**HEAD**: `ff436f3` (7 new commits on top of the original PR4 tip `6d42a30`: `4f33ef0` → `4eeea85` → `ca635e8` → `c6af408` → `5445d5c` → `8a5a597` → `ff436f3`)
**Trigger**: prior verify pass (1 CRITICAL — unscheduled note-title inline-edit) + a parallel 4R review fan-out (risk/resilience/readability/reliability) found 6 additional confirmed bugs/gaps. User approved fixing now, before PR5. Optimistic-locking/concurrency-control redesign explicitly declared out of scope.
**Mode**: Strict TDD
**Verdict**: **PASS — 0 CRITICAL, 0 WARNING, 1 SUGGESTION.** All 6 confirmed bug/gap fixes are genuine, independently re-verified with fresh live execution (not trusted from the fix agent's or apply-progress's claims). PR4 (original + fix pass) is safe to close as a whole.

## 0. Fresh test/lint run (re-confirmed, not trusted)

```
$ bin/rspec
197 examples, 0 failures
```
```
$ bundle exec rubocop
Inspecting 87 files
87 files inspected, no offenses detected
```
Matches the fix agent's claimed 197/197 green, 87 files/0 offenses exactly. Grew from the original PR4's 191/191 (+6: 2 invalid-`block_type`, 1 blank-blur, 1 checklist-race, 2 position-race).

## 1. Fix-by-fix independent verification

### Fix #1 — invalid `block_type` now 422, not 500 (`4f33ef0`)

`app/controllers/blocks_controller.rb#create` now wraps the whole method body in an implicit `rescue KeyError` that calls `Log.warn('block create rejected: unknown block_type', block_type:)` then `head :unprocessable_content`. Ran the new specs in isolation (`bin/rspec spec/requests/blocks_spec.rb -e "unrecognized block_type"` → 2/2 green), then **independently exercised it live with a different, more adversarial payload than the committed spec uses** (`block_type: 'DROP TABLE blocks;--'` instead of the spec's `'bogus'`), via a throwaway request spec against a real authenticated session:
```ruby
post note_blocks_path(note), params: { block_type: 'DROP TABLE blocks;--' }
expect(response.status).to eq(422)   # PASSED, not 500
```
**Confirmed genuine, not just claimed.** `KeyError` fires inside `Blocks::Content.class_for(block_type)`, called as an argument to `@note.blocks.build`, i.e. before any DB write — no partial/invalid Block row is ever built or persisted (the spec's `not_to change { note.blocks.count }` assertion is real, confirmed by reading `build_block`).

### Fix #2 — autosave skips blank-cleared field on blur (`4eeea85`)

`app/javascript/controllers/autosave_controller.js#save`: after the existing unmodified-value early-return, a **second** guard was added — `if (typeof currentValue === "string" && currentValue.trim() === "") return`. This is a real, additional check distinct from the unmodified-value guard (a field that was typed into and then cleared has a *different* current value than its original value, so the first guard alone would not catch it — the second guard is load-bearing, not redundant).

The new system spec (`spec/system/block_editor_spec.rb` "does not submit or persist a change when the field is edited then cleared back to blank before blur") genuinely exercises "type something, clear it, blur," not just "never typed anything": `field.set('Texto temporal')` (real edit) → `field.set('')` (real clear) → `blur(field)` (`send_keys(:tab)`, a real browser blur) → `sleep 0.5` (explicitly past the 300ms debounce window, avoiding the false-pass risk the fix's own commit message flags) → asserts `block.reload.content` still equals the **original** pre-edit content (`'Texto original'`), not the blank value. Ran in isolation: `bin/rspec spec/system/block_editor_spec.rb -e "cleared back to blank"` → 1/1 green (verified below alongside fix #3's isolation run). **Confirmed genuine — the test would have failed under the pre-fix JS**, since a bare unmodified-value comparison (`'' !== 'Texto original'`) would not have skipped the submit.

### Fix #3 — checklist toggle no longer clobbers concurrent sibling edits (`ca635e8`) — most important fix, deep-dive

Read `BlocksController#update`/`#update_checklist_toggle` line by line:
```ruby
def update
  return update_checklist_toggle if params[:block].key?(:toggle)
  ...
end

def update_checklist_toggle
  @block.reload                                    # re-reads CURRENT persisted content from the DB
  toggle = params.dig(:block, :toggle)
  index = toggle[:index].to_i
  checked = ActiveModel::Type::Boolean.new.cast(toggle[:checked])
  items = @block.content['items']                   # freshly-reloaded, not the stale render-time array
  items[index] = items[index].merge('checked' => checked)
  save_block({ 'items' => items })
end
```
`BlocksHelper#checklist_toggle_params` now submits only `{ index:, checked: }` (no items array at all), confirmed by direct read — the old full-array-resubmission code path is gone entirely (`git diff` shows the old 7-line `each_with_index.to_h` reconstruction deleted, replaced by a 2-line single-item lookup).

The new regression system spec is genuinely a 3-item-setup / edit-one / toggle-another / assert-survival test, not a restated happy path:
1. Creates a **3-item** checklist block (Item A/B/C, all unchecked).
2. `visit note_path(note)` — the page renders with the original content.
3. **After** the page has rendered, calls `block.update!(content: { items: [{'text' => 'Item A edited', ...}, ...] })` directly against the DB — simulating a genuinely concurrent edit that lands between page-render and the UI toggle click (exactly the clobbering scenario the bug described).
4. Clicks **item B's** checkbox in the still-open, now-stale-rendered page (`all('.checklist-item__checkbox-btn')[1].click`) — a *different* item than the one edited.
5. Asserts: item B shows as checked in the UI, item A's edited text (`'Item A edited'`) is still visible on the page, **and** `block.reload.content['items']` equals the DB record with A's edit intact + B's checked flag flipped + C untouched.

This is exactly the setup the user asked for: 3+ items, a persisted edit to one item, a toggle on a **different** item, and an assertion that the edited item survived. Ran in isolation (`bin/rspec spec/system/block_editor_spec.rb -e "does not clobber a concurrently-persisted edit"`) → 1/1 green, part of the same isolated run below.
```
$ bin/rspec spec/system/block_editor_spec.rb -e "cleared back to blank|does not clobber"
2 examples, 0 failures
```
**Confirmed a real regression-catching test.** Under the pre-fix code (full-array resubmission derived from the stale server-rendered state), this exact test would have failed: the resubmitted array would have contained item A's *pre-edit* text ("Item A"), clobbering the concurrent DB write — the test's final assertion (`'Item A edited'` still present) is precisely the assertion that would flip to failing under the old implementation. This is the single most load-bearing fix in the pass, and it holds up under close reading of both the controller logic and the test.

### Fix #4 — CI now runs the test suite (`c6af408`)

Read the full `.github/workflows/ci.yml` (all 4 jobs) and sanity-checked the new `test` job in detail, not just skimmed:
- **Postgres service matches `config/database.yml`'s test env.** `config/database.yml`'s `test:` block sets no explicit `host`/`username`/`password` (inherits `default`), meaning the `pg` gem falls back to libpq's standard `PGHOST`/`PGUSER`/`PGPASSWORD` environment variables — exactly what the job's `env:` block sets (`PGHOST: localhost`, `PGUSER: postgres`, `PGPASSWORD: postgres`), matching the Postgres service's `POSTGRES_PASSWORD: postgres` (default image user is already `postgres`, default port `5432:5432` matches `PGHOST: localhost` with no explicit port override, since 5432 is libpq's default). No config drift.
- **Health check is present and reasonable**: `--health-cmd pg_isready --health-interval 10s --health-timeout 5s --health-retries 5` — standard, correct pattern; `actions/checkout` → `ruby/setup-ruby` (bundler-cache) → Chrome → `db:test:prepare` → `bin/rspec` ordering is correct (DB prep before tests, Ruby/bundle before DB prep needs the `pg` gem and Rails env).
- **`bin/rails db:test:prepare` was independently verified to actually work**, not just assumed correct: dropped the local `daily_todo_list_test` database (`bin/rails db:drop`) to simulate a from-scratch CI runner, then ran `bin/rails db:test:prepare` — it recreated the database and loaded the schema from nothing, confirmed by immediately running `bin/rspec spec/models/block_spec.rb` (12/12 green) against the freshly-prepared DB. This is exactly the sequence CI will perform on every run (fresh runner, no pre-existing DB) — **would not silently pass-vacuously or fail on first real run**.
- **Chrome setup is consistent with the code's actual driver**: `spec/rails_helper.rb`'s system-spec config uses `driven_by(:selenium_chrome_headless)` (confirmed by grep), and `browser-actions/setup-chrome@v1` with `chrome-version: stable` is the standard action for provisioning a real Chrome binary so Selenium Manager can resolve a matching chromedriver — reasonable, not a known-broken combination.
- **`bundler-cache: true`** on `ruby/setup-ruby@v1` is present (matches the other 3 jobs' pattern) — bundle install runs automatically after cache restore, no missing-gems risk.
- **Action pin versions are internally consistent**: `actions/checkout@v6`, `ruby/setup-ruby@v1` are the *exact same* versions already used unchanged in the pre-existing `scan_ruby`/`scan_js`/`lint` jobs in this same file — no new/unproven action version was introduced for those two; only `browser-actions/setup-chrome@v1` is new to this file, and it is a widely-used, actively maintained action for this exact purpose.
- No `working-directory` override is needed (single-app repo, root `Gemfile`) — confirmed by the other 3 jobs' identical structure with no such override either.

**Conclusion**: the CI config is syntactically sound and plausibly correct, verified by actually reproducing the DB-bootstrap step locally rather than only reading the YAML.

### Fix #5 — retry-once on position-assignment race (`5445d5c`) — reasonableness of the stub-based test

Read `save_with_position_retry` closely: on `ActiveRecord::RecordNotUnique`, resets `block.position = nil` (so `Block#assign_next_position`'s `before_validation` callback recomputes `note.blocks.maximum(:position) + 1` fresh) and retries `save` exactly once; a second collision re-raises (`raise if retried`), not retried further. Confirmed against the real DB constraint: `db/schema.rb` has `t.index ["note_id", "position"], unique: true` and `Block` also has an app-level `validates :position, uniqueness: { scope: :note_id }` — meaning a `RecordNotUnique` at the DB layer can only occur via a genuine TOCTOU race (both concurrent requests pass the app-level validation before either commits), which is exactly the scenario the fix's comment describes.

Both new tests were run in isolation:
```
$ bin/rspec spec/requests/blocks_spec.rb -e "concurrent creates race"
2 examples, 0 failures
```
The "retries once and succeeds" test stubs `Block#save` via `allow_any_instance_of(Block).to receive(:save).and_wrap_original` to raise `ActiveRecord::RecordNotUnique` only on the first call, then calls the real original implementation on the second — this genuinely exercises the real retry branch (not a mocked-away no-op), and asserts `call_count == 2` (both invocations actually happened) plus a real DB row count change. The "does not retry a second time" test stubs `save` to always raise, confirming the un-retried second collision correctly re-raises rather than looping.

**Assessment of the judgment call**: the stub-based approach is a **reasonable substitute** given the constraint, not a shortcut that should be flagged. A genuinely deterministic two-connection race in this RSpec setup would require either (a) a second real `ActiveRecord` connection plus explicit thread synchronization barriers (`Thread.new` + `Queue`/`Mutex` to force both threads to pass validation before either commits) — inherently timing-sensitive and a common source of CI flakiness even when carefully written — or (b) `Block.transaction` + an explicit advisory lock, which is a **different, heavier design than what was actually implemented** (the retry-once approach deliberately does *not* add locking, consistent with the user's explicit out-of-scope decision on optimistic-locking/concurrency redesign). Since the implementation itself is a lightweight best-effort retry (not a locking guarantee), a stub that deterministically exercises the exact rescue branch being added is proportionate to the fix's own ambition — it proves the retry logic is wired correctly and triggers exactly once, which is everything the code path claims to do. Recommending a real 2-connection test here would be over-engineering the test relative to the (intentionally modest) fix. **Not flagged as a gap** — this is a legitimate engineering trade-off, correctly labeled as such in both the commit message and the code comment.

### Fix #6 — task 5.11 added for note-title inline-edit (`8a5a597`)

`tasks.md` Phase 5 line 82 (task 5.11) is concrete and actionable, not vague: it names the exact spec scenario ("Note title is directly editable inline"), the interaction pattern (click → editable input/textarea → autosave-on-blur), the JS to reuse (`autosave_controller.js`, explicitly citing the same two spec requirements that already govern block-level autosave), the controller action (`notes_controller#update`), the view artifact (`notes/_title.html.erb` show/edit partials), and RED/GREEN split. This is scoped at the same level of detail as the other Phase 5 tasks (5.1–5.10) — not a placeholder.

Confirmed **no implementation code leaked**: `git diff 6d42a30..HEAD -- app/controllers/notes_controller.rb config/routes.rb app/views/notes` is completely empty — zero changes to `notes_controller.rb`, zero new routes, zero new/changed files under `app/views/notes/` (still only `_add_block.html.erb`, `_note.html.erb`, `index.html.erb`, `show.html.erb`, all pre-existing). This fix is genuinely docs-only for this item, correctly deferred to PR5.

### Fix #7 — shared `login_as` system-spec helper (`ff436f3`)

Confirmed via `fd . spec/support` → only one file, `spec/support/system_helpers.rb`, and `rg -n "def login_as" spec -g "*.rb"` → exactly **one** match, inside `system_helpers.rb` itself. All 4 previously-duplicated definitions (`app_shell_spec.rb`, `note_editor_spec.rb`, `theme_toggle_spec.rb`, `block_editor_spec.rb`) were removed in the same commit's diff (confirmed via `git show ff436f3`, each file's diff is a pure deletion of its private `login_as`, no other logic touched). No leftover duplicates.

`spec/rails_helper.rb`'s newly-enabled `Rails.root.glob('spec/support/**/*.rb').sort_by(&:to_s).each { |f| require f }` line was previously commented-out **dead code** with no `spec/support/` directory existing at all pre-fix — confirmed the directory now contains exactly the one new file, so enabling the glob-require pulls in nothing unintended (no other support files exist yet to accidentally auto-load). Low future risk noted only as an SUGGESTION below (not a defect today).

## 2. Overall picture re-confirmed

- **Full diff, PR4 as a whole (original + fix pass) vs PR3 tip**: `git diff --stat 82f2607..HEAD -- . ':!vendor/javascript'` → 38 files changed, 1250 insertions(+), 86 deletions(-). Consistent growth from the original PR4's 1107-line figure (+143 lines across the 7 fix commits), matching the `git diff --stat 6d42a30..ff436f3` sub-total (12 files, 269 insertions, 84 deletions).
- **Scope discipline, fix pass only**: `git diff --name-only 6d42a30..ff436f3` → `.github/workflows/ci.yml`, `app/controllers/blocks_controller.rb`, `app/helpers/blocks_helper.rb`, `app/javascript/controllers/autosave_controller.js`, `openspec/changes/notes-core/tasks.md`, `spec/rails_helper.rb`, `spec/requests/blocks_spec.rb`, `spec/support/system_helpers.rb`, and 4 system spec files. **Zero** `folders_controller.rb`, zero `db/migrate/*`, zero `db/schema.rb` changes (confirmed via `git diff --stat 6d42a30..HEAD -- db/` → empty output) — no optimistic-locking/`lock_version` column or any schema redesign was introduced, consistent with the user's explicit out-of-scope decision. Grepped `blocks_controller.rb`/`block.rb` for `lock`/`Lock` — only doc-comment mentions explaining why locking was *not* added, no actual locking code.
- **Tests**: 197/197 green, fresh run, 0 flakes. **Rubocop**: 87 files, 0 offenses, fresh run.

## Issues

### CRITICAL
None. The original PR4's 1 CRITICAL finding (unscheduled note-title inline-edit) is resolved by fix #6 (task 5.11 added, correctly deferred to PR5, no implementation leaked).

### WARNING
None. All 4 of the original PR4 verify pass's WARNING-adjacent findings (invalid `block_type` 500, plus the 3 additional bugs found by the 4R fan-out — blank-autosave, checklist-clobber, position-race) are fixed and independently re-verified with fresh live execution.

### SUGGESTION
1. `spec/rails_helper.rb`'s now-enabled `spec/support/**/*.rb` autoload glob currently pulls in only the one intentional file (`system_helpers.rb`) — no risk today — but as more support files are added in future PRs (e.g. PR5's dialog/inline-edit system specs), anyone adding a `spec/support/*.rb` file should be aware it will now auto-load for **all** spec types (not just `type: :system`) unless they scope their own `RSpec.configure` block, since the glob-require itself is type-agnostic (only `system_helpers.rb`'s own `config.include SystemHelpers, type: :system` is scoped). Non-blocking, just a note for future support-file authors.
2. (Carried forward, unchanged, non-blocking) PR1's WARNING #1 factory-build gotcha (`FactoryBot.build(:block, trait)` invalid for every trait) and PR3's font-loading SUGGESTION remain open.

## Verdict

**PASS.** All 7 fix commits are genuine, not merely claimed — each was independently re-verified via live test execution (not source-reading alone), including: a live HTTP request with a novel adversarial `block_type` payload distinct from the committed spec (fix #1); confirmation that the "cleared to blank" system spec exercises a real type→clear→blur sequence past the debounce window, not a vacuous never-typed case (fix #2); a full read of the reload-then-flip controller logic plus confirmation the new system spec is a genuine 3-item/edit-one/toggle-another/assert-survival regression test that would fail under the pre-fix full-array-resubmission code (fix #3, the most important fix in the pass); an actual from-scratch DB-drop-and-recreate reproduction of the CI job's `db:test:prepare` step, not just YAML reading (fix #4); an assessment that the stubbed-single-collision test is a reasonable, proportionate substitute for a true 2-connection race test given the fix's own deliberately lightweight (non-locking) design (fix #5); confirmation task 5.11 is concretely scoped and zero title-editing implementation leaked into this pass (fix #6); and confirmation all 4 system spec files now share one helper definition with no leftover duplicates (fix #7). Full suite re-run fresh: 197/197 green, 0 flakes; Rubocop 87 files, 0 offenses. No scope creep: zero folder/note CRUD code, zero schema/migration changes, zero optimistic-locking redesign — all consistent with the user's explicit out-of-scope decisions.

**PR4 (WU4 block CRUD, original + fix pass) is safe to close as a whole. Recommendation: proceed to PR5 (WU5 folder/note CRUD, now including task 5.11 for note-title inline-edit), based off `sdd/notes-core-04-block-crud` (branch `ff436f3`). No further work needed on this branch before starting PR5.**

---

# Verification Report — notes-core (PR5: WU5 folder/note CRUD) — FINAL PR

**Branch**: `sdd/notes-core-05-folder-note-crud` off `sdd/notes-core-04-block-crud` tip `637eb3f`, off tracker `sdd/notes-core`, off `main`.
**Commits verified**: `4ae57f4` (default-name/title defaulting), `fc2d01c` (folder/note create/rename/cascade-delete), `17c6f10` (system specs, 2 real bug fixes), `b0dd87e` (tasks.md docs).
**Verdict**: **PASS** — 0 CRITICAL, 0 WARNING, 1 SUGGESTION. PR5 is the last PR in the chain; recommend full-chain final verify sanity pass (below), then archive, pending the parallel 4R fan-out review running separately on this same diff.

## 1. Test / lint evidence (fresh run, not trusted from apply report)

- `bin/rspec`: **232/232 green**, single run, no flake. Matches the apply agent's claimed figure exactly.
- `bundle exec rubocop app config spec`: **81 files inspected, 0 offenses**. Matches claim exactly.

## 2. Task completion (tasks.md Phase 5, 5.1–5.11)

All 11 tasks read as genuinely done, cross-checked against source, not just the checkbox:

- **5.1/5.2** `POST /folders` — `FoldersController#create` (`app/controllers/folders_controller.rb:15-22`) creates via `current_user.folders.create!`, `turbo_stream.append('folder-list', ...)`. Blank-name fallback lives in `Folder#default_name` (`before_validation`, `app/models/folder.rb:38-40`), covered by `spec/requests/folders_spec.rb:27-31` and `spec/models/folder_spec.rb`.
- **5.3/5.4** `POST /folders/:id/notes` — `NotesController#create` (`app/controllers/notes_controller.rb:35-42`) creates a blank note (`title: nil` → `Note#default_title` fills "Sin título") and responds with two turbo_stream ops: `update('main-panel', ...)` + `append("folder-#{id}-notes", ...)`, matching spec's "opens directly in editor, no full nav" requirement. Covered by `spec/requests/notes_spec.rb:123-144`.
- **5.5/5.6** Rename via context menu — `FoldersController#update` / `NotesController#update`, both reuse the `folders/_inline_form` partial (see reuse discipline below) and the `popover`-based `shared/_context_menu` partial. Covered by both request specs' rename `describe` blocks and the two system-spec "renames a folder/note" examples.
- **5.7/5.8** Contents-aware delete confirmation + cascade destroy — see dedicated section 3 below (read the actual count logic, not just the passing test, per instructions).
- **5.9** `spec/system/notes_crud_spec.rb` — 11 examples (Selenium headless), covers inline create (typed + blank-fallback), inline rename (folder + note), delete-copy (note/empty-folder/non-empty-folder-with-count), confirm-cascades, cancel-leaves-untouched, and title inline-edit. All real browser/JS interactions (hover-to-reveal actions, popover open/close, native `<dialog>`, Turbo Frame swap) — not `rack_test` stand-ins.
- **5.10** Reuse discipline — verified genuine, see section 4.
- **5.11** Note-title inline-edit — verified genuine, see section 5.

No unchecked tasks. No task where the code contradicts the checkbox.

## 3. Cascade delete — read the actual logic, not just the test

`FoldersController#confirm_delete` (`app/controllers/folders_controller.rb:34-44`):
```ruby
children_count = @folder.notes.count
body_copy = if children_count.zero?
              'Esta acción no se puede deshacer.'
            else
              "Esta acción también eliminará sus #{children_count} notas. No se puede deshacer."
            end
```
This is a live `COUNT` query against `@folder.notes` (scoped by `current_user.folders.find`, plain `set_folder`, no eager-load needed since it's a single aggregate query) — genuinely contents-aware, not a hardcoded/stubbed count. `NotesController#confirm_delete` always uses the plain copy unconditionally (a Note has no children of its own), which is correct per spec (Notes are always leaves).

Cascade itself: `Folder has_many :notes, dependent: :destroy` (`app/models/folder.rb:26`) and `Note has_many :blocks, dependent: :destroy` (`app/models/note.rb:31`) — both confirmed already existed from PR1, PR5 didn't need to add them, it only had to invoke `@folder.destroy!`/`@note.destroy!` and let AR's dependent-destroy chain walk. `spec/requests/folders_spec.rb:70-90` and the system spec's "removes the folder, its notes, and their blocks when confirmed" example both assert on actual DB row counts (`change(Folder, :count).by(-1).and change(Note, :count).by(-2).and change(Block, :count).by(-2)`), not just a 200 response — this is real proof of cascade, not a trusted-but-unverified claim.

**Confirmation copy exactness** verified against spec text byte-for-byte: plain = `"Esta acción no se puede deshacer."`, cascade = `"Esta acción también eliminará sus #{N} notas. No se puede deshacer."` — both the controller string and the spec.md requirement match exactly, including the accented characters.

## 4. Bullet N+1 fix — genuine regression catch, real eager-loading (not suppression)

`FoldersController` has two separate before_actions:
```ruby
before_action :set_folder, only: %i[update confirm_delete]
before_action :set_folder_with_children, only: [:destroy]
...
def set_folder_with_children
  @folder = current_user.folders.includes(notes: :blocks).find(params.expect(:id))
end
```
This is a genuine, scoped fix: `destroy` alone gets the `.includes(notes: :blocks)` preload; `update`/`confirm_delete` keep the plain `find` (they don't need the association graph). This is real eager-loading (an `.includes` call that changes the actual SQL issued — confirmed by reasoning through AR's `dependent: :destroy` walk: without the preload, `@folder.destroy!` triggers `notes.each { |n| n.destroy! }` which triggers `n.blocks.destroy_all` per note, i.e. 1 query for notes + N queries for blocks; with `.includes(notes: :blocks)`, both are loaded up front and the destroy walk uses the in-memory association cache), not a `Bullet.raise = false` suppression or an `n_plus_one_query_exceptions` config workaround (grepped `config/environments/test.rb` and `.bullet.yml`/inline config — no such exception list exists; `Bullet.raise = true` in `config/environments/test.rb:62` is unconditional). `spec/requests/folders_spec.rb`'s `DELETE /folders/:id` test (3 notes, 2 blocks) would have raised `Bullet::Notification::UnoptimizedQueryError` if the fix regressed, and passed. This is a genuine, narrowly-targeted fix, not a blanket workaround.

## 5. Stimulus identifier mismatch — confirmed fixed everywhere, no leftover typos

Stimulus's underscore→dash filename convention means `inline_edit_controller.js` registers under `inline-edit`. Grepped every `data-controller` attribute across `app/views/**/*.erb`:

```
folders/_folder.html.erb:8:    data-controller="collapse inline-edit"
notes/_note.html.erb:5:        data-controller="inline-edit"
notes/_title.html.erb:12:      data-controller="inline-edit"
shared/_sidebar.html.erb:8:    data-controller="collapse inline-edit"
```
All four call sites (folder row, note row, note-title wrapper, NOTAS section create-affordance) correctly use `inline-edit` (dash). No occurrence of the incorrect `inline_edit` (underscore) form anywhere in `app/views`. `data-action` attributes referencing the controller (`click->inline-edit#activate`, both in `_folder.html.erb`'s own markup and in `shared/_context_menu.html.erb`'s "Renombrar" button, which deliberately delegates to the *enclosing* row's `inline-edit` instance) are likewise consistently dashed. Confirmed genuinely fixed, not partially.

## 6. `<turbo-frame id="delete-dialog">` wrapper — structurally correct, verified end-to-end

Three-point ID match confirmed by direct source read:
1. **Shell** (`app/views/layouts/application.html.erb:49`): `<%= turbo_frame_tag 'delete-dialog' %>` — always-present, empty, rendered once per page for every signed-in view.
2. **Trigger** (`app/views/shared/_context_menu.html.erb:23-25`): the "Eliminar" `link_to` carries `data: { turbo_frame: 'delete-dialog' }`.
3. **Response** (`app/views/delete_confirmations/_dialog.html.erb:15-25`): the partial wraps its `<dialog>` in `<%= turbo_frame_tag 'delete-dialog' do %> ... <% end %>` — same id as the shell frame, so Turbo's frame-swap matches the response's frame element to the page's target frame by id and replaces it, instead of silently no-op'ing (the pre-fix bug: a bare `<dialog>` with no matching frame element in the response body).

End-to-end flow verified via the system spec, real browser execution:
- **Open**: `notes_crud_spec.rb`'s "confirming/cancelling delete" examples click the Eliminar link, then assert `page).to have_selector('dialog[open].delete-dialog')` — proves the frame swap + `dialog_controller#connect`'s `showModal()` actually fired.
- **Cancel leaves data untouched**: clicking `.delete-dialog__cancel` (wired to `click->dialog#close`, i.e. native `dialog.close()`, not a form submission) is asserted against `expect(page).to have_no_selector('dialog[open]')` AND `expect(Note.exists?(note1.id)).to be(true)` — genuinely proves no DELETE request was made, not just that the dialog visually closed.
- **Confirm actually deletes**: the "removes the folder, its notes, and their blocks when confirmed" example clicks the `button_to 'Eliminar', destroy_url, method: :delete` inside the dialog and asserts on both DOM absence (`have_no_selector('.folder__name', text: 'Trabajo')`) and DB row absence (`Folder.exists?`, `Note.exists?` ×2) — full round trip proven, not assumed.

## 7. Reuse discipline (task 5.10) — genuinely reused, not duplicated

- **`popover_controller.js`** (1 file, from WU4): used by both the WU4 add-block type picker (`notes/_add_block.html.erb`) and the new WU5 `shared/_context_menu.html.erb`. Zero duplicate popover logic added in PR5 — confirmed by reading `popover_controller.js`'s file header comment and its actual open/close/outside-click/escape logic, which is generic (no menu-specific code).
- **`inline_edit_controller.js`** (1 new file): reused across 4 view call sites — `folders/_folder.html.erb` (rename), `notes/_note.html.erb` (rename), `notes/_title.html.erb` (title inline-edit, task 5.11), and `shared/_sidebar.html.erb`'s NOTAS section (create). Generic `activate()` toggling `display`/`form` targets — no per-call-site subclassing or copy-paste.
- **`folders/_inline_form.html.erb`** (1 partial): reused for folder create (`folders/_new_form.html.erb`), folder rename (`folders/_folder.html.erb`), and note rename (`notes/_note.html.erb`) — 3 call sites, one template, only `url`/`method`/`value`/`placeholder`/`field_name` locals differ.
- **`shared/_context_menu.html.erb`** (1 partial): reused for folder rows and note rows, only `confirm_delete_path` local differs.
- **`autosave_controller.js`**: unchanged from WU4/PR4, reused as-is for note-title inline-edit (verified in section 8 below) — this is the strongest reuse claim since it inherits PR4's fix-pass behavior for free rather than needing its own reimplementation.

No new duplicate Stimulus controllers or duplicate partials were found; grepped for a second popover-like or inline-edit-like controller under `app/javascript/controllers/` — only the two new controllers (`inline_edit_controller.js`, `dialog_controller.js`) were added, both genuinely new capabilities (activate-swap and native-dialog-wrap), not overlapping with `popover`/`autosave`.

## 8. Note-title inline-edit (task 5.11) — reuses `autosave_controller.js` correctly, including PR4 fixes

`app/views/notes/_title.html.erb`:
```erb
<div id="note-title-<%= note.id %>" class="note-editor__title-wrap" data-controller="inline-edit">
  <h1 class="note-editor__title" data-inline-edit-target="display"
      data-action="click->inline-edit#activate"><%= note.title %></h1>
  <%= form_with url: note_path(note), method: :patch, class: 'note-editor__title-form',
        data: { controller: 'autosave', "inline-edit-target": 'form' }, hidden: true do %>
    <%= text_field_tag 'note[title]', note.title, class: 'note-editor__title-input',
          data: { action: 'focus->autosave#focus blur->autosave#save', "inline-edit-target": 'input' } %>
  <% end %>
</div>
```
This is the *same* `autosave` controller instance pattern used by block editing forms (`data-controller: 'autosave'` on the `<form>`, `focus->autosave#focus blur->autosave#save` on the field) — zero new autosave logic written for title editing. Read `autosave_controller.js` directly (not assumed): `save(event)` compares `currentValue` against `field.dataset.autosaveOriginalValue` (unmodified-blur skip) and separately no-ops if `currentValue.trim() === ""` (blank-skip) — both are the exact PR4 fix-pass behaviors, and title-editing gets them automatically since it's literally the same controller class, no fork. `NotesController#update` (`app/controllers/notes_controller.rb:52-59`) persists `note_params` (permits `:title` only) and responds with two turbo_stream replaces — one for the sidebar row (`notes/note`), one for `note-title-#{id}` (`notes/title`) — a single action correctly serving both the sidebar-rename caller and the title-inline-edit caller, exactly as documented in the controller comment. System spec `notes_crud_spec.rb:189-204` exercises the full click→type→blur→persisted flow with a real Selenium Chrome session and asserts both the DOM swap-back and `note.reload.title`.

## 9. Full-chain sanity check (this being the final PR)

- `git diff main..HEAD --stat`: 117 files changed, 6442 insertions(+), 27 deletions(-). Categories: models (`folder.rb`, `note.rb`, `block.rb`, `blocks/content/*`), controllers (`folders_controller.rb`, `notes_controller.rb`, `blocks_controller.rb`, `application_controller.rb`, `concerns/sidebar_navigable.rb`), views (`app/views/**` — folders/notes/blocks partials, icons, shared context-menu/dialog/sidebar, layout), JS (5 new/changed Stimulus controllers + `index.js`/`application.js` registration), CSS (`note_editor.css`, `notes_crud.css`, `sidebar.css`), migrations + `db/schema.rb`, `lib/log.rb`/`json_log_formatter.rb` (logging infra from the PR4 fix pass), CI config (`.github/workflows/ci.yml`), Gemfile/Gemfile.lock (Bullet + FactoryBot deps), `openspec/changes/notes-core/*` (proposal/design/specs/tasks/this verify-report), and specs (models/requests/system, factories, support helper). `vendor/javascript/@hotwired--turbo*` and `@rails--actioncable--src.js` are vendored JS bundles pulled in by the importmap setup, expected for a Hotwire/Turbo Rails app, not a stray addition. No unexplained/accidental files (e.g. no stray `.DS_Store`, no debug scripts, no commented-out dead files left behind).
- **All 4 originally-scoped capabilities genuinely implemented end-to-end**:
  - `notes-data-model` (PR1): migrations + models + `Blocks::Content::*` POROs — confirmed present, 232/232 suite includes their model specs green.
  - `app-shell` (PR2): sidebar grid, `collapse` controller, real Folder→Note tree, TABLEROS placeholder — confirmed present in `shared/_sidebar.html.erb`, exercised by `spec/system/app_shell_spec.rb`.
  - `note-editor` (PR3+PR4+PR5 5.11): position-ordered block render, add-block type picker, click-to-edit/autosave per-type forms, AND (as of this PR) the title-inline-edit requirement — confirmed all 6 note-editor spec.md requirements now have implementation + passing tests, including the previously-deferred title-edit requirement.
  - `notes-crud` (PR5): inline folder/note creation, rename, contents-aware delete confirmation, cascade delete, cancel-leaves-untouched — confirmed all 5 notes-crud spec.md requirements implemented and covered by both request and system specs.
- `git status --porcelain` on this branch shows no uncommitted product changes (only pre-existing `.atl/` cache housekeeping and an untracked `.codegraph/` index directory from this verify session's tooling, neither of which is part of the PR5 diff).

## Issues

### CRITICAL
None.

### WARNING
None.

### SUGGESTION
1. `FoldersController#confirm_delete` and `NotesController#confirm_delete` both hardcode their Spanish copy strings inline in the controller rather than through a shared constant/I18n lookup (e.g. `Folder::DELETE_COPY` or `t('notes_crud.delete_confirmation.leaf')`). Not a defect — the two strings are copied correctly and match spec.md exactly — but if a third deletable record type is ever added, or the copy needs to change, it would need updating in (at least) two places by hand today. Non-blocking; flagged for a future i18n/DRY pass if the app grows more deletable types.

## Verdict

**PASS.** All 11 Phase 5 tasks are genuinely complete, matching both tasks.md and the notes-crud/note-editor spec.md requirements, with real runtime evidence (232/232 `bin/rspec`, 0 rubocop offenses, both freshly re-run and matching the apply agent's claims exactly). The cascade-delete count logic, the Bullet N+1 fix, the two real bugs found via browser system-spec execution (Stimulus identifier mismatch, missing turbo-frame wrapper), the WU4-controller reuse discipline (task 5.10), and the note-title inline-edit's genuine reuse of `autosave_controller.js` (task 5.11, including its PR4 blank/unmodified-blur fixes) were all independently verified against source, not merely trusted from the apply report. This is the final PR in the notes-core chain (PR1-PR5); all 4 originally-scoped capabilities (notes-data-model, app-shell, note-editor, notes-crud) are now genuinely implemented end-to-end, and the full-chain diff (`main..HEAD`, 117 files) contains no stray or unexplained content.

**Recommended next step**: run a full-chain final verify pass (all 5 PRs together against the complete spec set) once the parallel 4R review fan-out (`review-risk`, `review-resilience`, `review-readability`, `review-reliability`) running on this same PR5 diff reports back, then proceed to `sdd-archive`.

---

# FULL-CHAIN FINAL VERIFY — notes-core (all 5 PRs, complete change)

**Branch**: `sdd/notes-core-05-folder-note-crud` (tip), chain: `01-data-model` → `02-app-shell` → `03-note-editor` → `04-block-crud` → `05-folder-note-crud`, off tracker `sdd/notes-core`, off `main`.
**HEAD confirmed**: `545a400` (`git log --oneline -5` → `545a400`, `2eeb283`, `0ed60fd`, `43f7caa`, `dd520d5` — all 5 requested commits present in that exact order).
**Trigger**: PR5's second post-verify fix pass (6 findings from a 4R review fan-out on the PR5 diff: 1 BLOCKER, 2 CRITICAL, 3 WARNING — all fixed in 4 commits) + final full-chain gate before `sdd-archive`.
**Mode**: Strict TDD.
**Verdict**: **PASS — 0 CRITICAL, 0 WARNING, 1 SUGGESTION (carried forward, non-blocking). Ready for `sdd-archive`.**

## 1. PR5 fix-pass re-verification (same rigor as the PR4 post-fix re-verify)

### 1a. `WriteFailureHandling` + `DeleteConfirmable` concerns — genuine, not vacuous

Read `app/controllers/concerns/write_failure_handling.rb` and `app/controllers/concerns/delete_confirmable.rb` directly:

- `rescue_from ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed, ActiveRecord::StatementInvalid, with: :handle_write_failure` — all three are real, realistic AR exceptions: `RecordInvalid` (bang-method validation failure), `RecordNotDestroyed` (`destroy!` callback abort), `StatementInvalid` (DB-level failure: dropped connection, deadlock, statement timeout). `handle_write_failure` calls `Log.warn('write action failed', message:, path:)` then `redirect_to root_path, alert: WRITE_FAILURE_ALERT` — not a silent swallow.
- Both `FoldersController` and `NotesController` `include WriteFailureHandling` and `include DeleteConfirmable`, confirmed by direct read of both controller files. All 6 write actions (`create`/`update`/`destroy` × 2 controllers) are covered — the concern's `rescue_from` is registered at the controller level, so it applies to every action, not just some.
- `DeleteConfirmable::PLAIN_DELETE_COPY` deduplicates the previously-duplicated `'Esta acción no se puede deshacer.'` literal (the SUGGESTION from PR5's first verify pass) — both controllers now reference the shared constant; the cascade-copy string (which differs per controller by count) is correctly left un-shared, since it's genuinely not identical text.
- **Test evidence is real, not tautological**: `dd520d5`'s 6 new request-spec examples (3 folders + 3 notes) stub `save!`/`destroy!` to raise `ActiveRecord::StatementInvalid` and assert `redirect_to(root_path)`, `flash[:alert]` present, `Log.warn` received, **and** — for the destroy case — that the record still exists post-failure (`Folder.exists?(folder.id)).to be(true)` / same for Note). This proves the rescue actually intercepts before/without completing the DB mutation, not just that a redirect happened. All 6 examples independently confirmed present and passing in the live 248/248 run below.

### 1b. `dialog_controller.js` error handling — genuine, wired correctly with its system spec

Read `dialog_controller.js` and `spec/system/notes_crud_spec.rb`'s new "delete confirmation error feedback" example together:
- JS: `data-action="turbo:submit-end->dialog#handleSubmitEnd"` on the `<dialog>` element (`_dialog.html.erb`); `handleSubmitEnd(event)` checks `event.detail.success` and calls `showError()` (reveals the `error` Stimulus target, `hidden = false`) when the submission did not succeed.
- View: `<p class="delete-dialog__error" data-dialog-target="error" hidden>No se pudo eliminar. Inténtalo de nuevo.</p>` — starts hidden, matches the JS's target/reveal logic exactly.
- System spec: opens the real dialog via a real click-through flow (hover → context menu → Eliminar), then dispatches a synthetic `turbo:submit-end` with `detail: { success: false }` (justified in a code comment: a genuine network-level failure isn't deterministically reproducible over Selenium without flakiness; dispatching the exact event the controller listens for exercises the real Stimulus wiring end-to-end). Asserts the error message becomes visible **and** `Note.exists?(note.id)).to be(true)` (the record was never actually deleted). This is a real behavioral assertion, not a smoke test — it would fail under the pre-fix `dialog_controller.js` (no `handleSubmitEnd`/`error` target existed at all before `0ed60fd`).

### 1c. Request-spec markup-regression guards — exact-string match confirmed against real rendered markup

Cross-read the 4 new request-spec assertions against the actual view source (not just the spec):
- `expect(response.body).to include('data-controller="collapse inline-edit"')` (folders create) — matches `app/views/folders/_folder.html.erb:8` **verbatim**: `<li id="<%= dom_id(folder) %>" class="folder collapsed" data-controller="collapse inline-edit">`.
- `expect(response.body).to include('data-controller="inline-edit"')` (notes create/update) — matches `app/views/notes/_note.html.erb:5` **verbatim**: `<li id="<%= dom_id(note) %>" class="note" data-controller="inline-edit">`.
- `expect(response.body).to include('turbo-frame id="delete-dialog"')` (both controllers' `confirm_delete`) — matches the real output of `turbo_frame_tag 'delete-dialog' do ... end` in `app/views/delete_confirmations/_dialog.html.erb:15`, which Rails' `turbo-rails` gem renders as `<turbo-frame id="delete-dialog">`.
- None of these are typo'd strings that would pass regardless of the real markup — each was checked byte-for-byte against the actual `.erb` source, not just assumed. A leftover `inline_edit` (underscore) typo or a missing/bare `<dialog>` (no frame wrapper) would make these exact assertions fail.

### 1d. Blank-rename and title-autosave regression tests — confirmed they exercise real guards, not vacuous no-ops

- **Blank-rename** (`43f7caa`): `PATCH /folders/:id` / `PATCH /notes/:id` with an empty `name`/`title` asserts the record falls back to `"Sin título"`. Confirmed `Folder#default_name` / `Note#default_title` are plain `before_validation` callbacks with no `on: :create` restriction (`grep` of `folder.rb`/`note.rb` confirms no `on:` scoping) — meaning they genuinely fire on `update!` too, not just `create!`. This test would fail if a future refactor accidentally scoped the callback to create-only.
- **Title-autosave regression** (`2eeb283`): two new system specs — unmodified-blur no-op and cleared-to-blank-blur no-op — for the note-title field specifically (previously only block-editing forms exercised `autosave_controller.js`'s guards directly). Both assert the field stays in edit mode (`.note-editor__title-input` still present, meaning no turbo_stream swap-back occurred because nothing was submitted) and `note.reload.title` is unchanged. The blank-blur case explicitly `sleep 0.5`s past the 300ms debounce window before asserting, avoiding the false-pass risk of asserting before the timer would have fired — same pattern PR4's fix-pass used for the equivalent block-level test. These are real regression guards on the *specific* title-field wiring (`notes/_title.html.erb`'s `data-controller="autosave"` usage), not the generic controller in isolation.

## 2. Full suite live run (fresh, this session)

```
$ bin/rspec
........................................................................................................................................................................................................................................................
Finished in 17.63 seconds (files took 0.71273 seconds to load)
248 examples, 0 failures
```
```
$ bundle exec rubocop app config spec
Inspecting 83 files
...................................................................................
83 files inspected, no offenses detected
```
Both **match the fix agent's claimed figures exactly** (248/248, 83 files/0 offenses). Growth from PR5's original 232 → 248 (+16) reconciled against the 4 fix commits: 6 write-failure-handling examples (`dd520d5`) + 7 markup/blank-rename request-spec examples (`43f7caa`) + 1 delete-error system spec (`0ed60fd`) + 2 title-autosave system specs (`2eeb283`) = 16. Exact match, no unaccounted-for test count drift.

## 3. Full-chain spec compliance — all 4 capability spec.md files checked together as a whole

Read all 4 spec files end-to-end (23 requirements total: 7 notes-data-model, 5 app-shell, 6 note-editor, 5 notes-crud) and cross-checked every requirement/scenario against implementation and test evidence spanning PR1–PR5, specifically looking for anything that fell through a PR boundary:

| Capability | Requirements | Status |
|---|---|---|
| notes-data-model | 7/7 | ✅ All implemented (PR1), independently re-verified in PR1's re-verify pass (136→248 test growth carries the same model specs forward unchanged) |
| app-shell | 5/5 | ✅ All implemented (PR2), including the highest-risk CSS Grid `:has()` reflow-past-50% requirement, independently deep-dived in PR2's verify pass |
| note-editor | 6/6 | ✅ All implemented: position order + type picker + append (PR3/PR4), static-render vs. click-to-edit per type incl. checklist toggle and table grid shape (PR3/PR4), autosave on blur incl. unmodified/blank no-op (PR4, generic) **and now specifically re-verified for the title field** (PR5 fix pass, §1d above), title directly editable inline (PR5 task 5.11) |
| notes-crud | 5/5 | ✅ All implemented: inline folder/note creation, rename via context menu (now incl. blank-rename edge case, PR5 fix pass), contents-aware delete copy (3 scenarios, exact-string-matched), cascade delete + cancel-untouched (both proven via real DB row-count assertions, not just 200 responses) |

No requirement or scenario was found unimplemented, untested, or silently dropped between PR boundaries. The one genuine cross-PR gap that did exist — the note-title inline-edit requirement having no assigned task after PR4 — was caught by PR4's own verify pass, converted into task 5.11, and delivered in PR5 (confirmed genuine in both PR5's original verify and this pass's §1d). No second instance of that failure mode was found on this pass.

## 4. tasks.md completeness — all 5 phases, including 5.11

All tasks across Phases 1–5 (1.1–1.9, 2.1–2.7, 3.1–3.4, 4.1–4.7, 5.1–5.11 = 38 tasks total) are marked `[x]` in `openspec/changes/notes-core/tasks.md`, and — per the per-PR verify passes plus this session's own source reads (§1 above) — every checked task corresponds to genuine, working code and a passing covering test, not just a checked box. No task found `[ ]` or contradicted by the current code state.

## 5. CI sanity — `test` job intact, unaffected by PR5

Read `.github/workflows/ci.yml` in full: the `test` job added during PR4's fix pass (`c6af408`) is present and unchanged in structure — Postgres 17 service with health check, `PGHOST`/`PGUSER`/`PGPASSWORD` env matching `config/database.yml`'s libpq fallback, Chrome setup via `browser-actions/setup-chrome@v1` (matches `driven_by(:selenium_chrome_headless)` in `rails_helper.rb`), `bin/rails db:test:prepare` → `bin/rspec` ordering. No PR5 change touched this file (`git diff main..HEAD -- .github/workflows/ci.yml` shows the file only appears once in history, from PR4's fix commit — confirmed no second/conflicting edit from PR5). No regression.

## 6. Scope discipline — full cumulative diff, `main..HEAD`

```
$ git diff main..HEAD --stat -- . ':!vendor/javascript' ':!.atl' ':!.codegraph'
116 files changed, 6353 insertions(+), 27 deletions(-)
```
Grepped the full file list for `board`/`drag`/`drop`/`sortable` (boards-core and the deferred drag-and-drop fast-follow) — **zero matches**. The only "board"-adjacent artifact is `app/views/shared/_tableros_placeholder.html.erb`, which is the explicitly-in-scope app-shell empty-state placeholder (spec: app-shell "TABLEROS renders an empty placeholder"), not real board functionality.

Files outside the obvious notes/folder/block/sidebar/CSS/JS-controller pattern were individually checked and are all legitimate, previously-reviewed carry-over from PR1's Log/JSON-formatter infra work (not new leakage): `.rubocop.yml`, `config/environments/{development,production,test}.rb`, `app/models/theming/preference.rb` + its spec (a one-line `Log.warn` added to an existing, pre-existing, unrelated cookie-parsing method — part of PR1's "wire logging into auth flows" commit, already reviewed in PR1's verify pass), `lib/tasks/auto_annotate_models.rake` (auto-generated by the `annotate` gem, dev-only), `app/controllers/home_controller.rb` + `app/views/home/index.html.erb` (deleted in PR2, replaced by `notes#index` per design.md's explicit migration instruction, already reviewed). No unexplained or unexpected file.

**Optimistic locking / concurrency control**: confirmed absent, as expected and explicitly intentional — this was repeatedly and explicitly deferred by the user across both PR4 and PR5 fix passes (documented in both fix-pass verify sections above). **Not flagged as a finding** per the explicit instruction for this pass; this is a known, documented scope decision, not a gap.

## Issues

### CRITICAL
None.

### WARNING
None.

### SUGGESTION
1. (Carried forward, unchanged, non-blocking, from PR5's first verify pass) The cascade-copy string (`"Esta acción también eliminará sus #{N} notas. No se puede deshacer."`) remains inline in both `FoldersController#confirm_delete` and `NotesController#confirm_delete` rather than a shared constant — the *plain* copy was already deduplicated into `DeleteConfirmable::PLAIN_DELETE_COPY` in this fix pass, but the cascade variant (which differs by controller only in whether it's ever reached, not in wording) was not further templated. Non-blocking; a future i18n/DRY pass if more deletable record types are added.

## Full-Chain Verdict

**PASS.** All 5 PRs (PR1 notes-data-model, PR2 app-shell, PR3 note-editor read-only, PR4 block CRUD, PR5 folder/note CRUD) are independently verified complete, and this final pass confirms:
- PR5's second fix pass (4 commits: `dd520d5`, `43f7caa`, `0ed60fd`, `2eeb283`) is genuine, not superficial — every fix independently re-verified against live source and live test execution, not trusted from the fix agent's claims: realistic rescued exception classes with real DB-write-prevention proof (§1a), a real Stimulus event-wiring fix confirmed against both the JS source and its system spec (§1b), exact-string markup assertions verified byte-for-byte against real `.erb` output (§1c), and blank-rename/title-autosave regressions confirmed to exercise real, non-scoped guards (§1d).
- Full suite: **248/248 green**, Rubocop: **83 files, 0 offenses** — both freshly re-run this session, exact match to the fix agent's claims.
- All 23 requirements across all 4 capability spec.md files (notes-data-model, app-shell, note-editor, notes-crud) are genuinely implemented and covered by passing runtime tests, cross-checked as a whole for the first time (not PR-by-PR) — no requirement fell through a PR boundary.
- All 38 tasks across Phases 1–5 (including 5.11) are `[x]` and genuinely done, matching real code.
- CI's `test` job is intact and correctly configured, unaffected by PR5.
- Full cumulative diff (`main..HEAD`, 116 files, 6353 insertions) contains zero boards-core or drag-and-drop leakage; all non-obvious files are legitimate PR1 Log-infra carryover, already reviewed.
- Optimistic locking/concurrency control is intentionally absent per explicit, repeated user scope decisions — correctly not flagged as a gap.

**The `notes-core` SDD change is complete, verified, and ready for `sdd-archive`.**
