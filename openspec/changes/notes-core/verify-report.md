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
