# Proposal: Initial Rails Scaffold (auth + DB + theming foundation)

## Intent

The project has no code — only `docs/design-brief.md` and planning artifacts. Before any product screen can be built, we need a working Rails app with auth, database, and theming plumbing in place. Establishing Devise and the `user_id`-ready model now (per the recorded architecture decision) avoids a costly retrofit later; wiring the cookie-driven theme now avoids a flash of the wrong theme on first paint.

## Scope

### In Scope
- `rails new` with latest stable Rails 8.x + Ruby 3.4.x (verify exact patch at scaffold time via `ruby -v` / `rails -v`), PostgreSQL adapter.
- Devise installed and functional end-to-end: sign up / log in / log out. Single user today, model kept multi-user-ready (no assumptions that preclude `user_id` later).
- PostgreSQL configured (`config/database.yml`, dev/test databases created and migrating).
- Theming base: CSS custom properties for the 14 color tokens (Light/Dark values from design-brief §Dark Mode), `prefers-color-scheme` as default, manual toggle persisted in a **cookie**, theme class rendered server-side on first paint.
- Confirm Hotwire (Turbo + Stimulus) is wired: `stimulus-rails`/`importmap` or bundler default present, `app/javascript/controllers/` ready with a working example (theme toggle Stimulus controller).

### Out of Scope
- Folder / Note / Block models and the note editor.
- Board / Column / Task models and the kanban board.
- Sidebar / App Shell UI, context menus, delete dialogs.
- SortableJS integration, per-note font switching, any product-facing screen.

## Capabilities

### New Capabilities
- `user-auth`: Devise-backed sign up, log in, log out; authenticated vs. anonymous access; multi-user-ready data model.
- `theming`: token-based light/dark theming via CSS custom properties, `prefers-color-scheme` default, cookie-persisted manual override rendered server-side (no FOUC).

### Modified Capabilities
- None.

## Approach

1. `rails new daily_todo_list -d postgresql` (confirm latest stable Rails 8.x / Ruby 3.4.x first). Init git.
2. Add & install Devise with full module set (`database_authenticatable`, `registerable`, `validatable`, `recoverable`, `rememberable`, `confirmable`); configure dev mailer (`letter_opener` or log delivery) for `confirmable`/`recoverable`. Generate `User` model + views; wire `authenticate_user!` and root/session routes. Sign-up route/view exist (model stays multi-user-ready) but are unlinked from the UI and guarded closed for this slice — no public registration yet.
3. Configure PostgreSQL; `db:create db:migrate`.
4. Add `app/assets/stylesheets` (or CSS bundling) with `:root` / `.theme-dark` custom properties for all 14 tokens; layout reads a cookie to set the theme class server-side; Stimulus controller toggles class + writes cookie; `prefers-color-scheme` as fallback default.
5. Verify Hotwire: Turbo present, Stimulus controllers dir active, example controller registered.
6. Add RSpec + SimpleCov + RuboCop per config (test-first per strict TDD).

## Affected Areas

| Area | Impact | Description |
|------|--------|-------------|
| repo root | New | `rails new` scaffold, Gemfile, git |
| `app/models/user.rb` | New | Devise user, multi-user-ready |
| `config/routes.rb`, `config/database.yml` | New | Devise routes, PG config |
| `app/views/layouts/application.html.erb` | New | server-side theme class from cookie |
| `app/assets/stylesheets/*` | New | 14-token CSS custom properties (light/dark) |
| `app/javascript/controllers/theme_controller.js` | New | toggle + cookie persistence |
| `spec/` | New | RSpec setup, auth + theming specs |

## Risks

| Risk | Likelihood | Mitigation |
|------|------------|------------|
| Wrong assumed Rails/Ruby patch versions | Med | Verify latest stable via CLI before `rails new`; pin in `.ruby-version`/Gemfile |
| Theme flash (FOUC) on first paint | Med | Render class server-side from cookie; do not rely on JS/localStorage alone |
| `onAccent` contrast inverted wrong in dark | Low | Follow design-brief per-token flip; verify contrast both directions |
| Devise defaults leak future multi-user assumptions | Low | Keep scoping ownership-ready; avoid single-user-only shortcuts |

## Rollback Plan

Foundational change with no prior state to preserve. Since this is the first commit, rollback = discard the branch / `git reset` to the pre-scaffold state (empty repo with only `docs/` and `openspec/`). No data migration to reverse.

## Dependencies

- Ruby 3.4.x and Rails 8.x toolchain installed locally.
- Running PostgreSQL instance for dev/test.

## Success Criteria

- [ ] `bin/rails server` boots; app renders a page.
- [ ] A user can sign up, log out, and log back in end-to-end.
- [ ] `bin/rspec` runs green (auth + theming specs present).
- [ ] Toggling theme persists across reload with no flash of the wrong theme (cookie-driven, server-rendered class).
- [ ] All 14 tokens defined with correct Light/Dark values; `prefers-color-scheme` respected as default.
- [ ] `app/javascript/controllers/` active with a registered Stimulus controller.

## Proposal question round — resolved

1. **Devise scope**: full module set (`database_authenticatable`, `registerable`, `validatable`, `recoverable`, `rememberable`, `confirmable`). Requires a working mailer (dev: `letter_opener` or log delivery) for `confirmable`/`recoverable`.
2. **Sign-up gating**: registration is **closed** for now — `registerable` stays wired at the model/route level (multi-user-ready), but the sign-up view/route is not linked from the UI and should reject unauthenticated sign-up attempts (e.g. behind a feature flag or simply unlinked + a guard) until explicitly opened later.
3. **CSS delivery**: Propshaft + plain CSS custom properties (Rails 8 default, no bundler).
4. **Theme cookie details**: defaults accepted — name `theme`, values `light`/`dark`, 1-year expiry, `SameSite=Lax`.
5. **Root route after login**: minimal authenticated placeholder page ("Sesión iniciada"), no App Shell yet — that arrives in the next change alongside real Folder/Board data.
