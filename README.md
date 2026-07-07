# Daily Todo List

A Rails 8 application scaffold with authentication (Devise) and a
cookie-based light/dark theme system.

## Requirements

- Ruby `3.4.9` (see `.ruby-version`)
- Rails `~> 8.1.3`
- PostgreSQL running locally (development and test databases)

## Getting started

```bash
bundle install
bin/rails db:create
bin/rails db:migrate
```

`config/database.yml` uses the default local Unix-socket PostgreSQL
connection — no extra configuration is needed for a standard Homebrew/local
PostgreSQL install.

### Boot the app

```bash
bin/rails server
```

Visit `http://localhost:3000`. Unauthenticated visits to any page redirect
to the sign-in form (`before_action :authenticate_user!` in
`ApplicationController`, with no exemptions — Devise's own controllers,
such as the sign-in page itself, are naturally exempt).

Confirmation and password-reset emails are delivered via `letter_opener` in
development, which opens the rendered email directly in your browser
instead of sending it.

## Running tests

```bash
bin/rspec
```

To also generate a SimpleCov coverage report (written to `coverage/`):

```bash
COVERAGE=true bin/rspec
```

System specs that exercise the theme toggle run through headless Chrome
(`driven_by(:selenium_chrome_headless)`), which requires a local Chrome
install; Selenium Manager resolves a matching `chromedriver` automatically.

Lint with:

```bash
bundle exec rubocop
```

## Theme system

Theme preference is stored in a `theme` cookie and resolved server-side on
every request, so the correct theme renders on first paint with no flash
of the wrong theme (no FOUC) and no client-side JavaScript dependency.

- **Cookie name**: `theme`
- **Valid values**: `"dark"` or `"light"` — anything else (missing, blank,
  or malformed) is treated as unset
- **Lifetime**: 1 year, `path=/`, `SameSite=Lax`

Resolution flow (`app/controllers/concerns/themeable.rb` +
`app/models/theming/preference.rb`):

1. `Themeable#set_theme` (a `before_action` on `ApplicationController`)
   wraps the raw `cookies[:theme]` value in `Theming::Preference`.
2. `Theming::Preference#value` returns `"dark"`/`"light"` for a valid
   cookie, or `nil` for anything else — it never raises, regardless of
   what the cookie contains.
3. The layout renders `<html data-theme="<%= current_theme.value %>">`
   unconditionally. When `#value` is `nil`, this renders as
   `data-theme=""` — the attribute is always present, just empty, rather
   than omitted. This is intentional and harmless: `app/assets/stylesheets/theme.css`
   never selects on bare attribute presence, only on `[data-theme="dark"]`
   / `[data-theme="light"]`, so an empty value falls through correctly to
   the OS-preference fallback below.
4. **No cookie set** → the empty `data-theme=""` attribute means none of
   the explicit-override CSS rules match, so `@media (prefers-color-scheme: dark)`
   decides the theme based on the browser/OS setting.
5. **Cookie set** → the explicit `[data-theme="dark"]` / `[data-theme="light"]`
   CSS rule always wins over the OS preference.

Clicking the theme toggle button runs the Stimulus controller
(`app/javascript/controllers/theme_controller.js`), which flips the
`data-theme` attribute on `<html>` immediately and writes the `theme`
cookie so the choice persists across reloads and future visits.

## Registration

New-user registration is **closed by default**. The `/users/sign_up` route
and controller are fully wired (multi-user-ready), but
`Users::RegistrationsController` rejects `new`/`create` requests unless
registration is explicitly opened, and no sign-up link is rendered
anywhere in the UI.

This is controlled by a single config flag in `config/application.rb`:

```ruby
config.x.registration_open = false
```

To open registration, set this to `true` (and restart the server). No
other code changes are required — the route, controller, and views are
already in place.
