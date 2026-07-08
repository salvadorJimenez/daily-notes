# Proposal: Auth Views Restyle (Auth Card)

## Intent

The five auth screens (Log In, Sign Up, Forgot/Reset Password, Resend Confirmation) were designed as a shared **Auth Card** (design-brief §5 Screens 5-9, §9), but the app still serves Devise's raw, unstyled gem defaults — off-brand, no token theming, no inline validation. Close the gap between the shipped design and the live auth UI. View-layer only; no new models or business logic.

## Scope

### In Scope
- Materialize + restyle the 5 Devise views to the Auth Card: `sessions/new`, `registrations/new`, `passwords/new`, `passwords/edit`, `confirmations/new` (only `shared/_links` exists locally today; the rest render from the gem).
- Restyle `shared/_links` into the centered, no-underline secondary-links row; keep sign-up unlinked.
- Apply existing `--color-*` tokens + `data-theme` from `theme.css` — no new tokens.
- Replace the raw "Toggle theme" text button in `application.html.erb` with the designed Theme Toggle icon button (sun/moon, 36×36, ghost, top-right) — behavior unchanged, presentation only.
- Inline per-field validation errors replacing Devise's default top error-summary list (the one non-CSS behavior change).
- New minimal password show/hide Stimulus controller.

### Out of Scope
- New Devise modules/config; registration-closed guard logic (unchanged).
- App Shell / Sidebar (`notes-and-boards`); drag-and-drop; any model/migration change.

## Capabilities

### New Capabilities
- `auth-views`: styled auth presentation layer — Auth Card layout across the 5 screens, inline per-field error rendering, password show/hide, themed toggle presentation, sign-up link kept absent.

### Modified Capabilities
- None. `user-auth` (auth behavior) and `theming` (token system) are reused substrate; their requirements do not change.

## Approach

Generate the missing Devise templates, then author shared partials (`_auth_card`, `_form_field` with leading icon + inline `error` helper text) consumed by all 5 screens. Add an `auth.css` (existing tokens only). Swap the layout's toggle for a Lucide sun/moon icon button (inline SVG, no new gem); extend `theme_controller` only to swap the icon. Add `password_visibility_controller` (importmap Stimulus, no inline JS → CSP-safe). Strict TDD: RSpec system specs first.

## Affected Areas

| Area | Impact | Description |
|------|--------|-------------|
| `app/views/devise/{sessions,registrations,passwords,confirmations}/*` | New | Auth Card templates |
| `app/views/devise/shared/_links.html.erb` | Modified | Restyled links row |
| `app/views/layouts/application.html.erb` | Modified | Icon toggle replaces text button |
| `app/javascript/controllers/theme_controller.js` | Modified | Icon swap only |
| `app/javascript/controllers/password_visibility_controller.js` | New | Show/hide toggle |
| `app/assets/stylesheets/auth.css` | New | Auth Card styles (existing tokens) |

## Risks

| Risk | Likelihood | Mitigation |
|------|------------|------------|
| Views not local yet → larger diff than a pure restyle | High | Generate then style incrementally |
| Inline errors regress error display/a11y | Med | System specs assert field-level errors; `aria-invalid`/`aria-describedby`; keep generic login flash |
| Duplicate/misplaced theme toggle | Low | Single instance, CSS-positioned top-right |

## Rollback Plan

View-layer only, no DB/model/migration changes. `git revert` the change branch (or delete new view/CSS/JS files and restore the layout button + gem-default views) fully restores prior behavior.

## Dependencies

- Existing: `theme.css` tokens, `theme_controller`, Devise install, importmap Stimulus.
- Lucide icons delivered as inline SVG partials (no new gem).

## Success Criteria

- [ ] 5 auth screens render the Auth Card per brief in both light/dark using existing tokens.
- [ ] Inline per-field errors shown; no top error-summary block.
- [ ] Password show/hide works; theme toggle is an icon button, top-right.
- [ ] No sign-up link exposed; registration-closed guard unchanged.
- [ ] `bin/rspec` green (RSpec, Strict TDD).

## Proposal question round — resolved

1. **Flashes**: restyle success/notice flashes into the Auth Card visual language, behavior unchanged. Confirmed.
2. **Copy**: exact Spanish headings/buttons/links from design-brief §5, verbatim. Confirmed.
3. **Accessibility**: invalid fields get `aria-invalid` + `aria-describedby` linking the inline error. Confirmed.
