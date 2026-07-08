# Design: Initial Rails Scaffold (auth + theming foundation)

## Technical Approach

Bootstrap a Rails 8 app (`-d postgresql`) that ships two capabilities only: `user-auth` (Devise, full module set, registration closed) and `theming` (14-token CSS custom properties, cookie-driven, server-rendered, no FOUC). Establish idiomatic Rails conventions (Propshaft, importmap, Stimulus, RSpec) with zero product models. Nothing generic is pre-built: the next change adds Folder/Note/Block and Board/Column/Task by dropping in models with a `user_id` FK — this slice only guarantees the foundation does not preclude that.

## Architecture Decisions

### Version pinning
| Choice | Alternatives | Rationale |
|--------|--------------|-----------|
| Pin exact patches into `.ruby-version` + `Gemfile` from live `ruby -v`/`rails -v` at scaffold time; target Ruby 3.4.x / Rails 8.x | Hardcode a guessed patch now; float (`~>`) unpinned | Reproducible builds without guessing a patch that may be wrong at apply time. Apply phase records the verified patches; `Gemfile.lock` freezes the rest. |

### Theme selector
| Choice | Alternatives | Rationale |
|--------|--------------|-----------|
| `data-theme` attribute on `<html>` (`data-theme="dark"`/`"light"`) | `.theme-dark` class | Attribute expresses a tri-state cleanly: unset (empty string) = follow `prefers-color-scheme`; explicit `"dark"`/`"light"` = override. A class only encodes "dark on/off" and muddies the media-query fallback. |

### Dev mailer (confirmable/recoverable)
| Choice | Alternatives | Rationale |
|--------|--------------|-----------|
| `letter_opener` in dev (`delivery_method :letter_opener`), `:test` in test | `:file`/log-only; MailCatcher | Confirmation/reset links open in the browser instantly with no external service; `:test` keeps specs assertion-friendly. |

### Registration closed but wired
| Choice | Alternatives | Rationale |
|--------|--------------|-----------|
| `Users::RegistrationsController < Devise::RegistrationsController` with a `before_action` guard on `new`/`create` that redirects unless `config.x.registration_open` (default `false`); no nav link | `devise_for skip: [:registrations]` (removes routes); full feature-flag gem | Route + controller + view stay wired and multi-user-ready, but registration is unreachable and rejected server-side. One guard, no hardened flag system. Flip one config line to open later. |

### Theme resolution: PORO + concern, not inline cookie reads
| Choice | Alternatives | Rationale |
|--------|--------------|-----------|
| `Theming::Preference` PORO (wraps a raw cookie string, validates against `%w[light dark]`, exposes `#value`/`#dark?`/`#light?`) + a `Themeable` concern on `ApplicationController` (`before_action :set_theme`, exposes `current_theme` to views via `helper_method`) | Read/parse `cookies[:theme]` directly in the layout ERB | Keeps the layout a dumb renderer (`<html data-theme="<%= current_theme.value %>">`). The PORO is unit-testable in isolation (invalid/missing/malformed cookie values → safe fallback) without booting a request. The concern makes theme support automatic for every future controller (Folder, Board, etc. in the next change) instead of re-implementing cookie parsing per controller — this is the scalability payoff of paying a small abstraction cost now. |

## Data Flow

Theme, first paint (no FOUC):

```
Request ─► Themeable#set_theme ─► Theming::Preference.new(cookies[:theme])
           ├─ valid "dark"/"light" ─► #value returns it ─► <html data-theme="..."> (explicit wins)
           └─ absent/invalid ───────► #value returns nil ─► <html data-theme=""> ─► CSS @media prefers-color-scheme decides
HTML arrives already themed ─► no JS needed for correct first paint
User clicks toggle ─► theme_controller: flip data-theme + write cookie (1yr, SameSite=Lax)
```

**Implementation note**: the layout renders `<html data-theme="<%= current_theme.value %>">` unconditionally (kept as a "dumb renderer" with zero branching, per the PORO/concern design above). When `#value` is `nil`, ERB interpolates it as an empty string, so the attribute is always physically present (`data-theme=""`) rather than omitted — never a bare/valueless attribute and never absent. This is functionally identical to "no attr" for CSS purposes: `theme.css` only selects on `[data-theme="dark"]`/`[data-theme="light"]` (never a bare `[data-theme]` presence selector), and `:not([data-theme="light"])` still matches an empty string correctly, so the `prefers-color-scheme` fallback cascade behaves exactly as intended. Verified live via `bin/rails runner` (see `verify-report.md`, PR3 scope).

Auth: unauthenticated request → `authenticate_user!` → Devise `sign_in` → `authenticated root` (`home#index`, "Sesión iniciada").

## File Changes

| File | Action | Description |
|------|--------|-------------|
| repo root (`Gemfile`, `.ruby-version`, `bin/`, `config/`) | Create | `rails new daily_todo_list -d postgresql`; add devise, letter_opener, rspec-rails, simplecov, rubocop-rails |
| `config/database.yml` | Modify | dev/test PostgreSQL |
| `config/initializers/devise.rb` | Create | Devise config, mailer sender |
| `config/environments/development.rb` | Modify | `letter_opener` delivery, `default_url_options` |
| `app/models/user.rb` | Create | Devise: database_authenticatable, registerable, validatable, recoverable, rememberable, confirmable |
| `db/migrate/*_devise_create_users.rb` | Create | `users` table (see contract) |
| `app/controllers/application_controller.rb` | Modify | `before_action :authenticate_user!`; `include Themeable` |
| `app/controllers/concerns/themeable.rb` | Create | `before_action :set_theme`; `helper_method :current_theme` |
| `app/models/theming/preference.rb` | Create | PORO: validates cookie value, exposes `#value`/`#dark?`/`#light?`, safe fallback to `nil` (→ CSS media-query decides) |
| `app/controllers/users/registrations_controller.rb` | Create | registration guard (closed) |
| `app/controllers/home_controller.rb` | Create | authenticated placeholder |
| `config/routes.rb` | Modify | `devise_for` (custom registrations), `authenticated root` |
| `app/views/layouts/application.html.erb` | Modify | `<html data-theme="<%= current_theme.value %>">`; import CSS — no cookie/parsing logic in the view |
| `app/assets/stylesheets/theme.css` | Create | 14 tokens: `:root`, media fallback, `[data-theme]` overrides |
| `app/javascript/controllers/theme_controller.js` | Create | toggle + cookie write |
| `spec/**` | Create | RSpec + SimpleCov + Capybara |

## Interfaces / Contracts

`users` columns: `email` (not null, unique idx), `encrypted_password` (not null); recoverable: `reset_password_token` (unique idx), `reset_password_sent_at`; rememberable: `remember_created_at`; confirmable: `confirmation_token` (unique idx), `confirmed_at`, `confirmation_sent_at`, `unconfirmed_email`; timestamps. No `user_id` on anything yet — future models add `belongs_to :user`.

CSS token structure (all 14 tokens as `--color-*`):
```
:root { /* LIGHT */ }
@media (prefers-color-scheme: dark) { :root:not([data-theme="light"]) { /* DARK */ } }
:root[data-theme="dark"] { /* DARK */ }   /* cookie override wins */
:root[data-theme="light"] { /* LIGHT */ }
```
Light→Dark hex: background `#F5F7FA`→`#0F172A`, surface `#FFFFFF`→`#1E293B`, inset `#EDF0F4`→`#26344A`, text `#1E293B`→`#F1F5F9`, secondary `#475569`→`#CBD5E1`, tertiary `#94A3B8`→`#64748B`, muted `#CBD5E1`→`#475569`, accent `#64748B`→`#94A3B8`, accentHover `#475569`→`#CBD5E1`, **onAccent `#FFFFFF`→`#0F172A`** (flips dark — never hardcode white on accent/error), border `#E2E8F0`→`#334155`, success `#22C55E`→`#4ADE80`, warning `#EAB308`→`#FACC15`, error `#EF4444`→`#F87171`.

## Testing Strategy

| Layer | What | Approach |
|-------|------|----------|
| Unit | User validations, registration-closed config default; `Theming::Preference` — valid `"dark"`/`"light"`, missing cookie, malformed/unexpected value all resolve safely | model spec + PORO spec (no request/DB needed) |
| Request | `authenticate_user!` redirect; sign-in flow; `GET/POST` registration rejected while closed; response includes correct `data-theme` attribute for a given cookie | request specs |
| System | Login end-to-end; theme toggle persists across reload with correct paint; cookie-absent honors `prefers-color-scheme` | Capybara |

Strict TDD: specs first (`bin/rspec`).

## Migration / Rollout

Single `devise_create_users` migration; `db:create db:migrate`. First commit — rollback = discard branch/`git reset` to pre-scaffold. No data to reverse.

## Open Questions

- [x] None blocking. Exact Ruby/Rails patches resolved at apply time from live CLI and frozen in `Gemfile.lock`.
