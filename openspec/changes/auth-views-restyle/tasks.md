# Tasks: Auth Views Restyle (Auth Card)

## Review Workload Forecast

| Field | Value |
|-------|-------|
| Estimated changed lines | ~750–1100 (5 templates + 2 partials + 6-8 icon partials + helper + auth.css + 2 Stimulus controllers + layout + 3 spec layers) |
| 400-line budget risk | High |
| Chained PRs recommended | Yes |
| Suggested split | PR 1 → PR 2 → PR 3 → PR 4 |
| Delivery strategy | ask-on-risk |
| Chain strategy | pending |

Decision needed before apply: Yes
Chained PRs recommended: Yes
Chain strategy: pending
400-line budget risk: High

### Suggested Work Units

| Unit | Goal | Likely PR | Notes |
|------|------|-----------|-------|
| 1 | `icon()` helper + icon partials + `auth.css` + `_auth_card`/`_form_field` shared partials + helper unit spec | PR 1 | Foundation; no screens yet. Base: main/tracker. ~250-350 lines |
| 2 | Login screen end-to-end: `sessions/new.html.erb` + `password_visibility_controller.js` + inline-error + visibility system/request specs | PR 2 | Proves partial machinery. Depends on PR 1. ~150-250 lines |
| 3 | Remaining 4 screens (registrations/passwords new+edit/confirmations) + `_links.html.erb` update + system specs | PR 3 | Reuses PR 1/2 pattern. Depends on PR 1 & 2. ~200-300 lines |
| 4 | Global theme toggle icon restyle + `theme_controller.js` additive swap + flash styling + specs | PR 4 | Depends on PR 1 only; can be sequenced or parallelized. ~100-150 lines |

Orchestrator: ask user for chain strategy (stacked-to-main / feature-branch-chain / size:exception) before `sdd-apply`.

## Phase 1: Foundation (icon system + shared partials)

- [x] 1.1 RED: `spec/helpers/application_helper_spec.rb` — `icon("mail")` returns inline SVG, `icon("unknown")` raises
- [x] 1.2 GREEN: Add `ApplicationHelper#icon(name, class:, **opts)` rendering `app/views/icons/_<name>.html.erb`
- [x] 1.3 Create `app/views/icons/_mail.html.erb`, `_lock.html.erb`, `_eye.html.erb`, `_eye_off.html.erb`, `_sun.html.erb`, `_moon.html.erb` (inline Lucide SVG, `stroke: currentColor`)
- [x] 1.4 Create `app/assets/stylesheets/auth.css` (existing `--color-*` tokens only); wire into Propshaft manifest matching `theme.css` (resolves design Open Question)
- [x] 1.5 Create `app/views/devise/shared/_auth_card.html.erb` (locals: `heading:`, `subtitle: nil`, `&block`)
- [x] 1.6 Create `app/views/devise/shared/_form_field.html.erb` (locals per design Interfaces; reads `resource.errors[attribute]` for `aria-invalid`/`aria-describedby`/inline error span)

## Phase 2: Core Implementation (Login end-to-end)

- [x] 2.1 RED: `spec/system/devise/sessions_spec.rb` — Login renders Auth Card fields/copy (spec: Log In renders correct fields), no sign-up link
- [x] 2.2 GREEN: Create `app/views/devise/sessions/new.html.erb` using `_auth_card`/`_form_field`
- [x] 2.3 RED: system spec — password visibility toggle swaps type + eye/eye-off icon (spec: Toggling visibility)
- [x] 2.4 GREEN: Create `app/javascript/controllers/password_visibility_controller.js`; wire into `_form_field` `password_toggle` branch
- [x] 2.5 RED: `spec/requests/devise/sessions_spec.rb` — bad credentials re-render with generic flash and NO per-field error (design.md decision #2: Devise's auth failure doesn't run resource validations, so `resource.errors` stays empty on this path — adjusted from the original "shows inline field error" wording, which doesn't apply to sessions#new; confirmed empirically via `bin/rails runner` before writing the spec)
- [x] 2.6 GREEN: confirmed `_form_field`'s existing error branch already satisfies 2.5 as-is (no-op on this screen: `has_error` is always false for a bad-credentials failure, so aria-invalid/aria-describedby/error span correctly never render); no code change needed beyond `_links.html.erb` Spanish copy + `auth.css` flash styling

## Phase 3: Remaining Screens

- [x] 3.1 RED: system specs for Sign Up, Forgot Password, Reset Password, Resend Confirmation (spec Scenarios per screen; no sign-up link on the 4 non-signup screens)
- [x] 3.2 GREEN: Create `registrations/new.html.erb`, `passwords/new.html.erb`, `passwords/edit.html.erb`, `confirmations/new.html.erb`
- [x] 3.3 Modify `app/views/devise/shared/_links.html.erb` — centered, no-underline; verify spec Scenario "No sign-up link exposed"

## Phase 4: Global Toggle & Flash

- [x] 4.1 RED: system spec — theme toggle icon reflects/toggles active theme and persists (spec: Icon reflects and toggles active theme)
- [x] 4.2 GREEN: Modify `app/javascript/controllers/theme_controller.js` additively (icon target, `connect()` sync, `toggle()` swap)
- [x] 4.3 GREEN: Modify `app/views/layouts/application.html.erb` — replace text toggle with `icon()` button (36x36, top-right, ghost); apply flash classes
- [x] 4.4 Verified (no-op): flash styling (spec: Flash renders in Auth Card styling) was already added in PR2 (`.flash`/`.flash-notice`/`.flash-alert` in `auth.css`) and is already exercised by existing specs — `spec/system/devise/confirmations_spec.rb` (`.flash.flash-notice`) and `spec/requests/devise/sessions_spec.rb` + `spec/system/devise/sessions_spec.rb` (`.flash.flash-alert`). `notice`/`alert` are the only two flash types used anywhere in this app (no `flash[:custom]` assignments found); no gap, no new spec needed.

## Phase 5: Verification & Cleanup

- [ ] 5.1 System spec sweep: all 5 screens render correctly under `data-theme=light` and `data-theme=dark`, no hardcoded colors (spec: Theme Token Fidelity)
- [ ] 5.2 Run full `bin/rspec`; fix regressions
- [ ] 5.3 Confirm no `devise:views` generator artifacts committed (design decision: hand-authored only)
- [ ] 5.4 Update `design.md` Open Questions — mark CSS manifest wiring resolved with chosen approach
