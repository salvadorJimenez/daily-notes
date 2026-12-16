# Daily Todo List

A personal workspace built with Rails 8 and Hotwire: a Notion-style **notes
editor** and Trello-style **kanban boards**, with authentication and a
server-rendered light/dark theme. No SPA, no separate frontend and no
JavaScript build step: HTML over the wire with Turbo and Stimulus.

The interface is in Spanish; code, specs and documentation are in English.

| The note editor (dark) | Boards (light) | Search |
|---|---|---|
| ![One continuous document with a checklist, callouts and a table](docs/screenshots/note-dark.png) | ![A kanban board in the light theme](docs/screenshots/board-light.png) | ![The sidebar filtered in place by a search term](docs/screenshots/search-dark.png) |

## Features

- **Notes**: Folder → Note. Each note is ONE continuous rich-text document
  (Tiptap/ProseMirror, stored as validated JSON): headings H1-H3, bold,
  italic and strikethrough from a floating bar, bullet lists and clickable
  checklists, tables with row and column controls, colored callouts, code
  blocks, and a `/` command menu in Spanish. No draggable sections — moving
  content is cut and paste. The note's folder is shown above its title, and
  deletion can be confirmed per user (or turned off).
- **Search and sorting**: search by title and by the text of your notes;
  the matching notes are the ones listed in the sidebar (arrow keys and
  Enter to pick one, and the term stays until you clear it). Sort notes by
  name, creation or last modification.
- **Boards**: Board → Column → Task kanban with a task detail modal.
- **Drag and drop**: reorder columns and tasks (across columns too), using
  native HTML5 drag and drop and a single Stimulus controller.

- **A sidebar that stays put**: fixed NOTAS/TABLEROS sections with sticky
  headers, the open note or board highlighted, and the scroll position,
  expanded folders and collapsed sections remembered between pages.
- **Light and dark theme**, resolved on the server so the first paint is
  correct (see [Theme system](#theme-system)).
- **Accounts**: Devise (confirmable, recoverable, rememberable). Sign-up is
  closed by default (see [Registration](#registration)).

## Quick start

Requirements: Ruby `3.4.13` (see `.ruby-version`; [rbenv](https://github.com/rbenv/rbenv)
or any version manager works), PostgreSQL running locally, and Google Chrome
if you want to run the system specs.

```bash
git clone <repository-url> daily-todo-list
cd daily-todo-list
bin/setup
```

`bin/setup` installs the gems, creates and migrates the databases, loads the
development sample data and starts the server at `http://localhost:3000`.
Use `bin/setup --skip-server` to only prepare the project, then
`bin/rails server` whenever you want to run it.

Sign in with the development sample account (created by `db/seeds.rb`, only in
`development`, never touches an account that already has data):

- Email: `dev@example.test`
- Password: `Test1234`

`config/database.yml` uses the default local Unix-socket PostgreSQL
connection, so a standard local install needs no configuration. To point the
app somewhere else, set `DATABASE_URL`.

Unauthenticated visits to any page redirect to the sign-in form. Confirmation
and password-reset emails open in your browser in development (`letter_opener`)
instead of being sent.

## Running tests

```bash
bin/rspec
```

To also generate a SimpleCov coverage report (written to `coverage/`):

```bash
COVERAGE=true bin/rspec
```

System specs (Turbo/Stimulus interactions, drag and drop, sidebar behavior) run
through headless Chrome (`driven_by(:selenium_chrome_headless)`), which requires
a local Chrome install; Selenium Manager resolves a matching `chromedriver`
automatically. Chromedriver is occasionally flaky: retry a failing system spec
once before investigating it as a bug.

The test environment enforces N+1 detection (Bullet raises), so an N+1 query
fails the spec that triggers it.

The same checks the CI runs:

```bash
bundle exec rubocop      # style
bin/brakeman             # static security analysis
bin/bundler-audit        # vulnerable gems
bin/importmap audit      # vulnerable JavaScript packages
```

## Architecture and documentation

- [`docs/architecture.md`](docs/architecture.md): stack, system and data-model
  diagrams, request flows and key design decisions.
- [`docs/design-brief.md`](docs/design-brief.md): UI/UX design brief.
- [`openspec/specs/`](openspec/specs/): the behavior of each capability, as specs.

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

The theme toggle button runs the Stimulus controller
(`app/javascript/controllers/theme_controller.js`), which flips the
`data-theme` attribute on `<html>` immediately and writes the `theme`
cookie so the choice persists across reloads and future visits.

## User settings (notes menu)

Signed-in users find a settings popover in the sidebar footer (the
`⋯` button between the email and "Cerrar sesión"). It holds the theme
toggle — for signed-in users there is no floating corner toggle (the
floating toggle only remains on signed-out pages such as login/register) —
plus four discrete-step note display preferences, stored per user in
columns on `users` (`note_font`, `note_text_size`, `note_line_height`,
`note_width`, same pattern as `notes_sort`):

- **Tipografía**: Sans / Serif / Mono. Applies to notes whose own
  `font_family` is sans; notes saved as serif or mono keep their font.
- **Tamaño de texto**: Pequeño / Normal / Grande / Muy grande
  (0.9375rem–1.25rem base for the note document).
- **Interlineado**: Compacto / Normal / Amplio (1.4 / 1.6 / 1.9).
- **Ancho del documento**: Angosto / Normal / Ancho / Completo
  (600px / 720px / 900px / no limit).

Choosing an option applies immediately (the `settings` Stimulus controller
sets `html[data-note-*]` attributes live) and PATCHes `/preference` in the
background; the layout renders the saved values server-side on the `<html>`
tag, so the choice survives reloads and Turbo navigations with no flash.
Headings, code blocks and table cells in the note document scale with the
base size; the editor chrome and the note title keep their fixed sizes.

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

In **development**, `config/environments/development.rb` already sets
`config.x.registration_open = true`, so you can create a local user at
`http://localhost:3000/users/sign_up`. You can also use the sample account
created by `db/seeds.rb` (see Quick start). Production keeps the closed default.

## How this was built

This project was built by a developer directing an AI coding agent, and the
working record is part of the repository so you can see how, and so anyone who
wants to continue the work starts with the full context:

- [`openspec/`](openspec/) holds the **spec-driven** record: the specs of record
  (`openspec/specs/`) and every delivered change with its proposal, specs,
  design, tasks and verification report (`openspec/changes/archive/`).
- [`odd/tasks/`](odd/tasks/) holds the **task-driven** record of the later work:
  one document per feature with the owner's requests quoted verbatim, numbered
  specs, the tasks with the commit that delivered each one, and an append-only
  log of decisions, evidence and corrections. A good one to start with is
  [`odd/tasks/notes-sidebar-improvements.md`](odd/tasks/notes-sidebar-improvements.md).

The way of working, as the records show it: the human states what is wanted and
makes the product decisions; the agent explores the code, proposes, and
implements in small reviewable commits; behavior changes are written
test-first (watching the test fail for the right reason before making it pass);
results are checked in a real browser, not only in specs; and a review pass is
run on risky changes.

To continue development: read the newest document in `odd/tasks/`, then the
specs in `openspec/specs/` for the behavior you are about to touch, and run the
checks above before and after your change.

## Security

Please report vulnerabilities privately; see [`SECURITY.md`](SECURITY.md).

## Contributing

Contributions are welcome. See [`CONTRIBUTING.md`](CONTRIBUTING.md).

## License

Released under the [MIT License](LICENSE).
