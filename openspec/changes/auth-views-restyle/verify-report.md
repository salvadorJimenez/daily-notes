# Verification Report — auth-views-restyle, PR2 scope (Phase 2: Login screen end-to-end)

**Change**: auth-views-restyle | **Mode**: hybrid (Engram + OpenSpec) | **Scope verified**: PR2 only (commit f039e8d, branch sdd/auth-views-restyle-02-login), building on PR1 (732fc22, verified separately)

## Git chain topology — VERIFIED REAL

```
main (1ce6541)
 └─ sdd/auth-views-restyle (tracker, 8d1912c: docs-only proposal/design/tasks)
     └─ sdd/auth-views-restyle-01-foundation (PR1, 732fc22)
         └─ sdd/auth-views-restyle-02-login (PR2, f039e8d) ← current HEAD
```
`git branch --contains 732fc22` → both PR1 and PR2 branches (not tracker) — confirms PR2 branched off PR1, not off the tracker directly, matching the feature-branch-chain strategy recorded in apply-progress. Matches claimed topology exactly.

## Test/lint evidence (actually executed, not assumed)

- `bin/rspec` → **58 examples, 0 failures** (matches expected).
- `bundle exec rubocop` → **46 files inspected, no offenses detected** (clean, matches expected).
- Manual server exercise (`bin/rails server`, curl + `bin/rails runner`, then torn down and test user cleaned up):
  - GET `/users/sign_in` → 200, styled Auth Card renders (`auth-card`, `auth-card__heading` "Iniciar sesión"), mail/lock icon partials inlined (`_mail.html.erb`, `_lock.html.erb` HTML comments visible in output), `_form_field`/`_auth_card` partials actually rendered (not raw Devise markup — confirmed via Rails' `<!-- BEGIN ... -->` partial trace comments in dev mode).
  - POST bad credentials → HTTP 422, response contains `flash flash-alert">Invalid email or password.`, zero occurrences of `aria-invalid`, zero occurrences of "Crear cuenta". Confirms generic-flash-only behavior (design.md decision #2) and no sign-up leakage.
  - POST valid credentials → HTTP 303 redirect to `http://127.0.0.1:3099/` (authenticated root).
  - `theme=dark` cookie → `data-theme="dark"` on `<html>`; `theme=light` cookie → `data-theme="light"` — both render `.auth-card`, tokens only (no hardcoded hex in `auth.css`, confirmed via `rg "#[0-9a-fA-F]{3,6}"` — zero matches).
  - Read `password_visibility_controller.js` source: `toggle()` sets `this.inputTarget.type = willReveal ? "text" : "password"` (correct password↔text swap) and toggles `.hidden` class on `showIcon`/`hideIcon` targets — matches spec's "Toggling visibility" scenario exactly. Also verified via existing system spec `find_field('Contraseña')[:type]` assertions (password → text → password), which passed in the 58/58 run.
- Scope discipline: `git diff 732fc22 f039e8d -- app/views/devise/registrations app/views/devise/passwords app/views/devise/confirmations app/views/layouts/application.html.erb app/javascript/controllers/theme_controller.js` → **empty diff**. PR2 touches none of these — confirmed clean.

## Phase 2 task compliance (tasks.md)

| Task | Status | Evidence |
|---|---|---|
| 2.1 RED: sessions_spec.rb system spec | PASS | `spec/system/devise/sessions_spec.rb` exists, covers fields/copy/no-signup-link scenario, part of 58/58 green |
| 2.2 GREEN: `sessions/new.html.erb` via `_auth_card`/`_form_field` | PASS | File confirmed using both partials; manual render trace confirms no raw Devise markup |
| 2.3 RED: password visibility toggle system spec | PASS | Covered in same sessions_spec.rb, passing |
| 2.4 GREEN: `password_visibility_controller.js` + wiring | PASS | Controller created, correctly toggles `type` attr and icon visibility; wired into `_form_field`'s `password_toggle` branch via Stimulus scope/targets |
| 2.5 RED (adjusted wording): bad-credentials generic-flash-only, no per-field error | PASS | `spec/requests/devise/sessions_spec.rb` asserts flash present, `aria-invalid`/`aria-describedby`/`form-field__error` absent; independently reproduced via curl |
| 2.6 GREEN: `_form_field` error branch confirmed no-op on this screen | PASS | Confirmed empirically — Devise's Warden failure-app recall never populates `resource.errors`, so `has_error` is always false here; no code change was needed, documented in view comment and design.md decision #2 |

Deviation from original wording (2.5/2.6) is a WARNING-class design deviation, not a spec violation — it does not break any spec.md requirement; spec.md's "Inline Per-Field Validation Errors" requirement scenarios describe general form validation, not specifically the login-failure path, and the login screen's own spec.md scenario ("Log In renders correct fields") does not mention per-field errors at all. No CRITICAL issue.

## Spec.md scenario compliance (Login-relevant only; other 4 screens out of PR2 scope, correctly deferred to PR3)

| Scenario | Status | Evidence |
|---|---|---|
| Log In renders correct fields | PASS | System spec passing + manual HTML inspection: heading, Email, Password, Recordarme checkbox, primary button, both links present, no "Crear cuenta" |
| Invalid submission shows inline error | N/A for Login (structurally impossible per Devise auth-failure path) | Deviation, not a violation — documented in design.md decision #2, empirically reproduced (curl: zero `aria-invalid` on bad-credentials response) |
| Toggling visibility | PASS | System spec + controller source review + manual HTML inspection of rendered eye/eye-off icons and Stimulus targets |
| Icon reflects and toggles active theme | OUT OF SCOPE for PR2 (correctly deferred — layout/theme_controller.js untouched, confirmed via empty scope-diff) | N/A |
| Flash renders in Auth Card styling | PASS | `.flash`/`.flash-notice`/`.flash-alert` styled in auth.css (tokens only), reproduced live via curl on bad-credentials POST |
| Screen renders under both themes | PASS | Manual cookie-driven light/dark verification, both render `.auth-card` correctly, zero hardcoded hex in auth.css |
| No sign-up link exposed (Login) | PASS | Manual HTML inspection + curl bad-credentials response: zero "Crear cuenta" occurrences; `_links.html.erb` structurally excludes sign-up unconditionally |

## Design deviations (from apply-progress, cross-checked against code)

1. **Login-failure spec asserts generic-flash-only** — WARNING, not CRITICAL. Structurally correct per Devise's Warden failure-app recall behavior (fresh unvalidated resource, empty `resource.errors`). Confirmed independently via curl reproduction in this verify pass, not just trusting the apply-progress note.
2. **`_links.html.erb` copy translated to Spanish now (pulled forward from PR3)** — WARNING, scope note only. Confirmed harmless: PR3's task 3.3 remains scoped to centering/no-underline CSS, not copy; PR2's `git diff` shows only the 2 links Login uses were touched at the content level, all 3 links now in Spanish (fine since Spanish is the project's actual copy target either way, not accidental scope creep affecting other screens' behavior).
3. **Flash CSS styling pulled forward from Phase 4** — WARNING, scope note only. CSS-only addition; `application.html.erb` (PR4's actual scope: the icon-button toggle) is untouched, confirmed via scope-diff.
4. **`icon()`'s `**opts` doesn't forward to the SVG tag** — WARNING (pre-existing PR1 gap, not a PR2 regression). Worked around via a wrapping `<span data-password-visibility-target="...">` in `_form_field.html.erb` rather than modifying icon partials — confirmed by reading `application_helper.rb` (`icon(name, **opts)` only extracts `:class`, drops the rest) and the wrapping-span pattern in `_form_field.html.erb`. Does not block PR2; noted for future PRs needing data-attrs directly on an icon element.

None of the 4 deviations break a spec.md requirement scenario relevant to PR2's scope. No CRITICAL issues found.

## Final Verdict

**PASS** — Phase 2 (Login screen end-to-end) is complete, all 6 tasks done, 58/58 tests green (independently re-run), RuboCop clean (independently re-run), scope discipline verified via empty diff against out-of-scope files, and the login flow (render, bad-credential flash, valid-credential redirect, password toggle, light/dark theming, no-signup-link) was independently exercised live against a running server rather than relying solely on the existing test suite.

**Issue counts**: CRITICAL: 0 | WARNING: 4 (all pre-documented scope/design deviations, none spec-breaking) | SUGGESTION: 0

Ready to proceed to PR3 (Phase 3: remaining 4 screens) per the chain plan.
