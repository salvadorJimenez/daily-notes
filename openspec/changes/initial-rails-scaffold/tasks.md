# Tasks: Initial Rails Scaffold (auth + theming foundation)

## Review Workload Forecast

| Field | Value |
|---|---|
| Estimated changed lines | ~1800–2500 (rails new/Gemfile.lock ~800–1200 generated + ~1000–1300 app/spec code) |
| 400-line budget risk | High |
| Chained PRs recommended | Yes |
| Suggested split | PR1 scaffold → PR2 auth ∥ PR3 theming → PR4 integration |
| Delivery strategy | auto-chain |
| Chain strategy | feature-branch-chain |

Decision needed before apply: No (resolved: auto-chain / feature-branch-chain)
Chained PRs recommended: Yes
Chain strategy: feature-branch-chain
400-line budget risk: High

### Suggested Work Units

| Unit | Goal | PR | Notes |
|---|---|---|---|
| 1 | Scaffold, gems, RSpec/SimpleCov/RuboCop, DB | PR1 | Base main; mostly generated — size:exception candidate |
| 2 | Devise/User, registration guard, login/logout/session | PR2 | Base PR1; depends on Unit 1 |
| 3 | Theming PORO, Themeable, CSS tokens, Stimulus toggle | PR3 | Base PR1; parallel-safe with Unit 2 |
| 4 | Home controller, integration specs, docs | PR4 | Base PR2+PR3 merged |

**PR1 delivered** (branch `sdd/initial-rails-scaffold-01-scaffold`, base tracker `sdd/initial-rails-scaffold`): 79 files changed / 2770 insertions vs. tracker. Exceeds the 400-line budget as forecast — accepted as the `size:exception` candidate called out above (raw `rails new` + `Gemfile.lock` output, no hand-written logic to slice further). PR2 and PR3 branch off `sdd/initial-rails-scaffold` in parallel next.

## Phase 1: Scaffold & Tooling

- [x] 1.1 `rails new daily_todo_list -d postgresql`; commit — ran as `rails new . -d postgresql --skip-test --skip-bundle` (existing dir became the Rails root; `daily_todo_list` is the derived module name). Commit `f416421`.
- [x] 1.2 Pin Ruby/Rails patch in `.ruby-version`/`Gemfile` from live CLI versions — verified live: Ruby 3.4.9, Rails 8.1.3; `rails new` pinned both automatically (`.ruby-version` → `3.4.9`, `Gemfile` → `gem "rails", "~> 8.1.3"`). No extra commit needed (already correct in `f416421`).
- [x] 1.3 Add gems (devise, letter_opener, rspec-rails, simplecov, rubocop-rails, capybara); `bundle install` — commit `64432f9`. Swapped default `rubocop-rails-omakase` for `rubocop-rails` per design.md.
- [x] 1.4 `rails generate rspec:install`; wire SimpleCov + Capybara in `rails_helper.rb` — commit `47dc432`. `bin/rspec` binstub added. SimpleCov gated behind `COVERAGE=true` (starts at the top of `spec_helper.rb`, before app code loads).
- [x] 1.5 Add `.rubocop.yml` — commit `bf1bc19`. `rubocop-rails` plugin, `Style/Documentation` disabled, `Layout/LineLength` 120, spec/config blocks excluded from `Metrics/BlockLength`. `bin/rubocop -A` run once; zero offenses.
- [x] 1.6 Configure `database.yml`; `rails db:create` — commit `1bc7297`. Generated `database.yml` worked as-is (Unix socket, Homebrew PostgreSQL 16) — no edits needed. `db:create` + `db:schema:load` (test) verified; added `spec/requests/health_spec.rb` smoke spec (`bin/rspec` green, 2/2).

## Phase 2: Devise/User [depends: 1]

- [ ] 2.1 RED `spec/models/user_spec.rb` — Devise modules, multi-user validations
- [ ] 2.2 GREEN `devise:install`; configure `initializers/devise.rb`, dev letter_opener
- [ ] 2.3 GREEN `devise User` migration — add confirmable/rememberable/recoverable columns
- [ ] 2.4 GREEN `db:migrate`; add 6 Devise modules to `user.rb` until 2.1 green
- [ ] 2.5 REFACTOR verify second-user scenario, no collision

## Phase 3: Registration Guard [depends: 2]

- [ ] 3.1 RED `spec/requests/users/registrations_spec.rb` — sign-up rejected while closed
- [ ] 3.2 GREEN `users/registrations_controller.rb` — closed-by-default guard
- [ ] 3.3 GREEN update `routes.rb` — custom devise_for, authenticated root
- [ ] 3.4 RED request spec — no sign-up link rendered anywhere
- [ ] 3.5 GREEN confirm layout has no sign-up affordance

## Phase 4: Login/Logout/Session [depends: 3]

- [ ] 4.1 RED `spec/requests/sessions_spec.rb` — login success, wrong password, unknown email (generic error), reload persists, logout clears
- [ ] 4.2 GREEN `home_controller.rb` (authenticated placeholder)
- [ ] 4.3 GREEN `before_action :authenticate_user!` in `application_controller.rb`
- [ ] 4.4 GREEN tune Devise config until 4.1 green
- [ ] 4.5 REFACTOR `spec/system/login_spec.rb` — full login→root→logout

## Phase 5: Theming PORO + Concern [depends: 1; parallel to 2–4]

- [ ] 5.1 RED `spec/models/theming/preference_spec.rb` — valid/missing/malformed cookie fallback
- [ ] 5.2 GREEN `theming/preference.rb` (`#value`/`#dark?`/`#light?`)
- [ ] 5.3 RED request spec — `Themeable` sets `current_theme` helper
- [ ] 5.4 GREEN `concerns/themeable.rb`; include in `application_controller.rb`
- [ ] 5.5 RED request spec — `data-theme` attribute matches cookie/absence
- [ ] 5.6 GREEN layout — `<html data-theme="<%= current_theme.value %>">`

## Phase 6: CSS Tokens + Toggle [depends: 5]

- [ ] 6.1 `theme.css` — 14 tokens, `:root`, media fallback, `[data-theme]` overrides
- [ ] 6.2 Import `theme.css` in asset manifest
- [ ] 6.3 RED `spec/system/theme_toggle_spec.rb` — cookie set (1yr, SameSite=Lax), reflects, survives reload, no-cookie honors OS
- [ ] 6.4 GREEN `theme_controller.js`; register in Stimulus index
- [ ] 6.5 REFACTOR confirm 6.3 green

## Phase 7: Verification [depends: 4, 6]

- [ ] 7.1 `COVERAGE=true bin/rspec` — all specs green
- [ ] 7.2 `bundle exec rubocop` — autocorrect
- [ ] 7.3 Document setup in README
