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
