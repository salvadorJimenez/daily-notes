# Design: Auth Views Restyle (Auth Card)

## Technical Approach

View-layer only. Hand-author the 5 missing Devise templates plus two shared partials (`_auth_card`, `_form_field`) that encode the design-brief §9 Auth Card. Add `auth.css` using existing `--color-*` tokens (theme.css, id 47 — reused, not redefined). Deliver Lucide icons as server-rendered inline-SVG partials via an `icon()` helper (CSP-safe, no gem). Add `password_visibility_controller`; extend `theme_controller` additively for sun/moon swap. Restyle the existing global toggle in place. Strict TDD: RSpec/Capybara system specs first. Spanish copy is verbatim from brief §5 (this UI is Spanish by project convention).

## Architecture Decisions

### Decision: Hand-author templates, do NOT run `rails generate devise:views`

| Option | Tradeoff | Decision |
|--------|----------|----------|
| `devise:views` generator | Dumps ALL views (edit, unlocks, mailers, `_error_messages`) in default markup we'd rewrite; **overwrites our intentional no-signup `shared/_links`** | Rejected |
| Hand-author exactly 5 templates + 2 partials | Smaller, intentional diff; no clobbering; every line is Auth Card markup | **Chosen** |

Rationale: we replace 100% of the gem markup anyway; the generator adds noise and regression risk on an existing override.

### Decision: Inline per-field errors by omission + `resource.errors[attr]`

Devise's top summary comes from the `shared/_error_messages` partial. Since we author the templates, we simply never include it. `_form_field` reads `resource.errors[attribute]` (per-attribute message array). When non-empty: add `error` modifier class, `aria-invalid="true"`, and `aria-describedby` linking a `<span id=...>` holding the first message (Caption/`--color-error`). `sessions/new` keeps the generic flash — bad-credential failures don't populate per-field `resource.errors` (Devise uses a flash alert), matching the "keep generic login flash" mitigation.

### Decision: `icon()` helper over inline SVG per view or a gem

| Option | Tradeoff | Decision |
|--------|----------|----------|
| `inline_svg` gem | New dependency (proposal forbids) | Rejected |
| `image_tag` to `.svg` | Can't recolor via `currentColor`/tokens | Rejected |
| `icon(name, **opts)` → `render "icons/#{name}"` | Inline SVG, `stroke: currentColor` themes with tokens, reusable, CSP-safe | **Chosen** |

`ApplicationHelper#icon` renders partials in `app/views/icons/_<name>.html.erb`. Set: `mail, lock, eye, eye_off, sun, moon` (+ `check`/`square` if Remember-me needs it).

### Decision: Keep the theme toggle global, restyle in place

| Option | Tradeoff | Decision |
|--------|----------|----------|
| Move to auth-only partial | Regresses non-auth pages (loses toggle on home); risks duplication when App Shell later adds its own | Rejected |
| Keep single global button in layout, restyle as icon | One instance satisfies auth now AND the future shell (brief §9); CSS-positioned top-right 24px | **Chosen** |

Matches proposal risk mitigation "single instance, CSS-positioned top-right."

### Decision: Icon swaps via `hidden` toggle, not innerHTML

Both icons (eye+eye_off / sun+moon) are pre-rendered inline; controllers toggle a `hidden` class on targets. No SVG markup in JS → CSP-safe, keeps icon source single. `theme_controller` change is **additive**: existing `data-theme`+cookie flip untouched; add an icon target + `connect()` to sync initial state and a swap line in `toggle()`.

## Data Flow (invalid submit)

    POST -> Devise controller -> validation fails -> re-render :new with resource.errors
      -> _form_field reads resource.errors[attr] -> error class + aria-invalid + aria-describedby span

## File Changes

| File | Action | Description |
|------|--------|-------------|
| `app/views/devise/sessions/new.html.erb` | Create | Auth Card: email+password, remember, links |
| `app/views/devise/registrations/new.html.erb` | Create | Auth Card: email+password+confirm |
| `app/views/devise/passwords/new.html.erb` | Create | Forgot: email only |
| `app/views/devise/passwords/edit.html.erb` | Create | Reset: new+confirm password (hidden token) |
| `app/views/devise/confirmations/new.html.erb` | Create | Resend confirmation: email |
| `app/views/devise/shared/_auth_card.html.erb` | Create | Card shell: wordmark, heading, subtitle, content block |
| `app/views/devise/shared/_form_field.html.erb` | Create | Label + leading icon + input + inline error + optional eye toggle |
| `app/views/devise/shared/_links.html.erb` | Modify | Centered, no-underline, sign-up still absent |
| `app/views/icons/_*.html.erb` | Create | Inline Lucide SVGs |
| `app/helpers/application_helper.rb` | Modify | `icon(name, **opts)` |
| `app/views/layouts/application.html.erb` | Modify | Icon toggle replaces text button; flash classes |
| `app/javascript/controllers/theme_controller.js` | Modify | Additive sun/moon swap |
| `app/javascript/controllers/password_visibility_controller.js` | Create | Toggle type + eye icon |
| `app/assets/stylesheets/auth.css` | Create | Auth Card styles (existing tokens) |

## Interfaces

- `_auth_card` locals: `heading:`, `subtitle: nil`, `&block` (body).
- `_form_field` locals: `form:`, `attribute:`, `type:`, `icon:`, `label:`, `resource:`, `autocomplete:`, `required: true`, `password_toggle: false`.
- `icon(name, class: "", **opts)` → inline SVG string.

## Testing Strategy

| Layer | What | Approach |
|-------|------|----------|
| System | 5 screens render Auth Card; invalid submit shows inline field error (not top list); password show/hide; theme icon swaps + persists; no sign-up link | Capybara, TDD-first |
| Request | passwords/confirmations invalid re-render 200 with field error | RSpec |
| Unit | `icon` renders known SVG, unknown raises | Helper spec |

## Migration / Rollout

No migration. View/CSS/JS only; `git revert` restores gem defaults + text toggle.

## Open Questions

- [x] Confirm at apply time how `auth.css` joins the Propshaft load path — mirror how `theme.css` is wired through the single `stylesheet_link_tag :app` (added tag vs. manifest `@import`).

  **Resolved (PR1, `app/assets/stylesheets/auth.css`):** No manifest edit needed. Propshaft's `stylesheet_link_tag :app` in `app/views/layouts/application.html.erb` already bulk-includes every stylesheet under `app/assets/stylesheets/`, the same way it already picks up `theme.css`. Dropping `auth.css` in that directory is sufficient — it is auto-bundled alongside `theme.css` with zero additional wiring.
