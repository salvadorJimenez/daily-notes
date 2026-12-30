# Architecture

Daily Todo List is a server-rendered Rails 8 application: a Notion-style notes
editor (Folder → Note, one continuous rich-text document per note) and a
Trello-style kanban (Board → Column → Task) behind Devise authentication. The
browser is driven by Hotwire (Turbo + Stimulus); there is no SPA, no separate
frontend and no JS build step.

## 1. Stack at a glance

| Layer | Technology |
|---|---|
| Runtime | Ruby 3.4.13, Rails 8.1.4.1, Puma (Thruster/Kamal for deployment) |
| Database | PostgreSQL (`jsonb` for the note documents and legacy block content) |
| Auth | Devise: database_authenticatable, registerable (closed by default), validatable, recoverable, rememberable, confirmable; `letter_opener` in development |
| Front end | Turbo (Drive, Frames, Streams) + Stimulus, importmap, Propshaft, plain CSS files (no bundler) |
| Observability | `Log` helper + `JsonLogFormatter` (JSON lines in production), Warden auth hooks, Bullet (raises on N+1 in test) |
| Quality | RSpec, FactoryBot, Capybara + headless Chrome, SimpleCov, RuboCop, Brakeman, bundler-audit |
| CI | GitHub Actions: Brakeman + bundler-audit, importmap audit, RuboCop, RSpec (Postgres 17) |

## 2. System overview

```mermaid
flowchart TB
  subgraph Browser
    TD[Turbo Drive / Frames / Streams]
    ST[Stimulus controllers<br/>editor · autosave · collapse · composer · dialog · settings · settings_modal<br/>inline_edit · popover · sortable · task_draft · date_field · labels · checklist · column_header · theme · password_visibility]
  end

  subgraph Rails["Rails application"]
    direction TB
    AC[ApplicationController<br/>authenticate_user! · Themeable · SidebarNavigable]
    subgraph Controllers
      NC[Notes / Folders]
      BC[Boards / Columns / Tasks / Labels]
      DV[Devise + Users::RegistrationsController]
    end
    subgraph Concerns["Controller concerns"]
      WF[WriteFailureHandling]
      DC[DeleteConfirmable]
      PR[PositionRetryable]
    end
    subgraph Domain["Models and POROs"]
      M1[User · Folder · Note · Block legacy]
      M2[Board · Column · Task · Label · TaskLabel · ChecklistItem]
      PO[Positionable concern]
      BCt[Notes::Document<br/>Tiptap JSON document validator]
      TP[Theming::Preference]
    end
    V[Views: layouts · shared sidebar · per-resource partials<br/>delete_confirmations · icons]
  end

  DB[(PostgreSQL)]

  TD -->|HTML / turbo_stream| AC
  ST -->|fetch PATCH / Turbo forms| AC
  AC --> Controllers
  Controllers --> Concerns
  Controllers --> Domain
  Controllers --> V
  Domain --> DB
  V -->|HTML, turbo_stream| TD
```

## 3. Data model

Every table but the `task_labels` join carries `user_id`, so ownership checks
never need a join. Ordered
children share `Positionable` and are protected by unique `(parent_id, position)`
indexes.

```mermaid
erDiagram
  USERS ||--o{ FOLDERS : owns
  USERS ||--o{ NOTES : owns
  USERS ||--o{ BOARDS : owns
  USERS ||--o{ COLUMNS : owns
  USERS ||--o{ TASKS : owns
  FOLDERS ||--o{ NOTES : contains
  NOTES ||--o{ BLOCKS : "legacy rows (discarded later)"
  BOARDS ||--o{ COLUMNS : "ordered columns"
  COLUMNS ||--o{ TASKS : "ordered tasks"
  BOARDS ||--o{ TASKS : "denormalized board_id"
  USERS ||--o{ LABELS : owns
  BOARDS ||--o{ LABELS : "own color labels"
  TASKS ||--o{ TASK_LABELS : carries
  LABELS ||--o{ TASK_LABELS : "on cards"
  USERS ||--o{ CHECKLIST_ITEMS : owns
  TASKS ||--o{ CHECKLIST_ITEMS : "checklist, creation order"

  BLOCKS {
    string block_type "legacy: paragraph heading checklist bulleted_list table"
    jsonb content "shape validated per type"
    int position
  }
  NOTES {
    string title
    jsonb body "ONE Tiptap document, validated by Notes::Document"
    int position
  }
  FOLDERS {
    string name
  }
  BOARDS {
    string name
    int position
  }
  COLUMNS {
    string name
    int position
  }
  TASKS {
    string name
    text description
    date due_on "optional"
    int position
  }
  LABELS {
    string name "unique per board, ignoring case"
    string color "red amber green blue violet gray"
  }
  TASK_LABELS {
    bigint task_id "unique with label_id"
    bigint label_id
  }
  CHECKLIST_ITEMS {
    string text "at most 200 characters, 50 per task"
    boolean done
  }
```

Notes always live inside a folder (`notes.folder_id` is `NOT NULL`). Deleting a
parent destroys its children (`dependent: :destroy`). A note's content is its
`body` document. The legacy `blocks` table still exists (empty in the
development database, where the old rows were discarded after a backup in
continuous-editor T7e/S8); a production database, if any, needs its own
backup and confirmation before its old block content is discarded.

## 4. Request flows

### Editing a note (continuous document, autosave)

```mermaid
sequenceDiagram
  participant U as User
  participant E as editor_controller.js (Tiptap)
  participant C as NotesController
  participant V as Notes::Document
  participant DB as PostgreSQL
  U->>E: type in the document
  E->>C: PATCH /notes/:id (debounced JSON body, base_version, editor_session)
  C->>DB: lock the row (Notes::BodyWrite)
  C->>V: validate the document allowlist
  V-->>C: valid / errors
  C->>DB: UPDATE notes SET body, body_version + 1
  C-->>E: 204 (or 409 changed elsewhere, or 422 + visible status)
```

Leaving the note flushes a pending save; a failed save shows a visible
status and the next edit retries. `editor/note_drafts.js` keeps the text in
`sessionStorage` until the server has it, so it survives leaving and reloading.
The note page is never cached by Turbo: Back shows what the server holds.

### Version conflicts

A save never overwrites what another tab or device wrote since:

- **Note body.** `notes.body_version` counts changes of the body (a rename does
  not). A save is accepted when the body is the stored one, when its
  `base_version` is current, or when its `editor_session` wrote last (a flush
  while a save is in flight, a retry after a lost answer). Otherwise the answer
  is 409 and nothing changes. The editor stops saving, turns read-only and keeps
  the text, also through a reload, offering "Usar la versión nueva" or "Guardar
  la mía". A save refused after the note was left shows a notice. The kept text
  lives in that tab only: there is no version history.
- **Cards.** `tasks.edit_version` counts changes of the name, description, due
  date, labels and checklist, not moves: a dialog only sends a column the user
  chose. The task dialog sends the version it shows; saving a stale one answers
  409 with the typed values and the current version, so saving again overwrites
  on purpose. `tasks.edit_token` lets the dialog that wrote last send again. A
  card rename and drag send no version; a rename reports its step
  (`X-Task-Edit`), which carries a draft kept by this browser along.

### Reordering (columns, tasks)

`sortable_controller.js` (native HTML5 drag-and-drop) sends
`PATCH .../reorder` (or `PATCH /tasks/:id/move` across columns). The server
renumbers the whole sibling scope with `Positionable#reposition_scope!`
(two-phase renumber under a row lock). `PositionRetryable` retries a create
once when two concurrent inserts compute the same next position. A move the
server refuses is reverted; on a 404 (the board changed elsewhere)
`board_reload.js` then fetches the board and adds, moves, renders again or
removes columns and cards on screen. Composers are never rendered again, a
rename being typed is held by `kept_edits.js`, and what holds typed text and
was deleted elsewhere stays, out of the drag and drop, saying so. Note blocks
are no longer reorderable (continuous-editor T7b/S5): the note is one
continuous document and content is moved by cut and paste.

### Adding cards and columns

`composer_controller.js` turns "+ Agregar tarjeta" (foot of a column) and
"+ Agregar columna" (slot at the end of the columns row) into an in-place
composer; only one is open at a time and a request in flight blocks a second
submit. `POST /columns/:id/tasks` answers with the appended card and the new
column count, leaving the composer open; `POST /boards/:id/columns` only
appends the column, and the composer closes itself unless the next name is
already typed. "Más opciones" loads `GET /columns/:id/tasks/new` into the
`task-detail-dialog` frame; its Save posts to the same create action with
`column_id`, limited to that board. The composer keeps the name until that
dialog is here, and says why when it cannot be loaded. A failed create answers
422 (never a redirect), so the typed text stays.

### Late responses

Nothing that is being typed is replaced or closed by an answer that arrives
late:

- A column rename renders only the header and its rename field, a folder rename
  only its row and rename field, so what is half-typed in their cards, composer
  or notes stays (`column_header_controller.js` applies what follows the
  column's name).
- `kept_edits.js` holds a Turbo Stream that would replace a rename field being
  typed in: it is rendered when the field is closed without saving and dropped
  when the field's own save is answered. An open title field is told the new
  title instead, so its next save is not refused as a conflict.
- Each rendering of a task dialog has a `dialog_token`: a save closes only the
  dialog that sent it, a delete only that task's dialog, and a late failed
  answer is not rendered over another open dialog.
- A dialog's fields are disabled while its save is under way.

A deletion is the exception: the empty state goes through.

### Failed and redirected saves

`failed_responses.js` is the one handler for the forms that hold typed text:
the task dialogs, both composers and every inline create or rename row opt in
with `data-keep-on-failure`. An answer that is not a success, or that was
redirected (an expired session answers with the login page), is never rendered:
the form stays as it was, with a message in its `[data-failure-message]`
element saying whether the session ended (with a link that signs in from a new
tab), the record was deleted elsewhere, the browser is offline or the save
failed. After a lost session or a refused CSRF token, the next send first takes
a fresh token from a new page of the same user. The one failed answer Turbo
does render is the server's own re-render of a task dialog (a failed write or a
version conflict), marked with `X-Form-Rerendered`. The label editor's requests use the same messages.

A task dialog can list a checklist item or a label deleted since it was opened:
the save drops ids that exist nowhere and keeps the rest; an id of another
task, board or user is still a 404 with nothing written.

A composer closes when focus leaves it, keeping the typed text as a draft
(Esc and the close button discard it); a request in flight or a shown error
keeps it open. `task_draft_controller.js` does the same for the two task
dialogs on a backdrop click and on leaving the page (Turbo would otherwise
cache an open dialog): unsaved edits stay in memory (never saved on their own)
until that dialog is reopened, saved or cancelled, and a reload asks first. A
restored field that was written since the draft was made keeps the newer value,
unless the card's version changed elsewhere: then everything typed comes back
and saving it is a conflict first.
The dialog also sends the column it was opened with (`column_was`), so saving
never undoes a move made since. The delete confirmation does not use it.

### Settings dialog

The sidebar's settings button opens "Configuración" (`shared/_settings_dialog`),
a modal native `<dialog>` with two tabs: Apariencia (theme and warm intensity)
and Notas (font, text size, line height and width, with a preview).
`settings_modal_controller.js` opens and closes it, returns focus to the button,
drives the tabs and closes it before Turbo caches the page. There is no save
button: `settings_controller.js` sets `data-note-*` on `<html>` and saves each
note choice in the user's account with `PATCH /preference`, and
`theme_controller.js` keeps the theme in this browser's cookies.

Each preference is saved one request at a time, with only the latest choice
waiting, so the server gets them in order. When that cannot be saved, the
screen goes back to the stored value and a notice says why
(`notifyFailure` in `failed_responses.js`).

### Board views

A board shows as cards (columns side by side, 188px to 260px wide) or as a
grouped list (columns as stacked sections, cards as compact rows). Both are the same partials and
Stimulus controllers: `board_view.css` keys the list layout on
`.board-view[data-view]`. The choice is `users.board_view` (`cards` by
default), rendered by the server on first paint. The header switcher changes
the attribute in place and saves it with `PATCH /preference` through
`settings_controller.js`, which also clears Turbo's snapshot cache so that
browser Back cannot bring the previous view back.

### Due dates

`tasks.due_on` is an optional date, set, changed and cleared in the task
detail and creation dialogs; a value that is not an ISO date is a validation
error, never a silent clear. Cards and list rows show it through
`DueDateHelper`: "Hoy", "Mañana", "22 dic" (with the year when it is not the
current one) or "Venció 15 dic". "Today" is the user's local day: an inline
script in the layout stores the browser's time zone in the `time_zone`
cookie (loading a signed-in page again when it was missing or old), and UTC is
the fallback. A card in a Done column is never shown as overdue:
`board_view.css` hides the prefix and the colour under `data-muted`, which
also follows a card dragged across columns. Labels are rendered by the server,
so a page left open past midnight keeps yesterday's until its next render.

### Color labels

Each board has its own labels: a name (one line, at most 30 characters, unique
in the board ignoring case) and one of six colors, drawn with the
`--color-label-*` tokens. Both task dialogs offer the board's labels as
checkboxes drawn as pills; the choice is sent as `task[label_ids][]`, looked up
in the task's own board (any other id is a 404 with nothing written, except a
deleted label's, which is ignored) and saved
by the task's own save (`Task#chosen_labels`). It is part of the unsaved draft.
Cards and list rows show the pills in creation order; the board page preloads
`task_labels: :label`.

The detail dialog also edits the labels (`/boards/:board_id/labels`) without
leaving it: `labels_controller.js` fetches create and update, so the unsaved
task edits around them stay, and applies the turbo streams (options, editor
rows, the cards that show the label); a rejection is a 422 with the message as
plain text. Those requests go one at a time, and "Guardar" first applies the
rows still unapplied, sending the task only once they are saved. Deleting uses the delete confirmation, which says how many cards
carry the label, and never deletes a card. Deleting a task or column removes
its assignments; deleting a board removes its labels too.

### Checklists

A task has up to 50 checklist items (`checklist_items`), each one line of at
most 200 characters, listed in creation order. Both task dialogs edit them as
rows of the task form (`checklist_controller.js` adds, removes and counts
them; nothing is sent until the dialog is saved), so Cancelar drops the changes.
The rows travel as `task[checklist_items_attributes]`, Rails nested attributes
scoped to the task: another task's item id is a 404 with nothing written, a
deleted item's row is ignored, a
removed row is sent with `_destroy`, a blank one is ignored (an emptied item is
removed), and a request without the key leaves the items alone. The unsaved
draft keeps the list as one hidden value, which the checklist controller shows
again on `task-draft:restored`.

Cards show "n/m" with a progress bar and list rows "n/m", highlighted when
complete; a task without items shows neither. Pages that render many cards
preload `checklist_items`. Deleting a task, column or board removes the items;
moving a task keeps them.

### Sidebar rendering and navigation

`SidebarNavigable` preloads the user's folders (with notes) and boards once per
request so the persistent sidebar (`shared/_sidebar`) renders without N+1
queries. Opening a note is a normal page visit; the sidebar is re-rendered
server-side each time (the current note's folder is rendered open). The
sidebar search box is an in-place filter, not a dropdown: `GET /search?q=`
answers JSON `{"note_ids": [...], "short": true|false}` (title OR the text
of the note's document — and, until the legacy block discard step runs, the
old block contents too — scoped to the current user) and the `search`
Stimulus controller hides every note/folder row not in the id set, restoring
the full tree when the query is cleared.

### Screens after a delete or a rename

Deleting what is open (a note, the folder of the open note, the open board)
streams the empty state into the main panel, and `reset_url_controller.js` takes
the address and tab title back to the root's. A rename of the open folder or
board also renames the breadcrumb, or the heading and tab title. A Turbo Stream
that changes the sidebar clears Turbo's snapshot cache
(`sidebar_state_controller.js`), so Back and Forward show current names;
`composer_controller.js` puts typed card and column names back into the page
fetched again.

### Delete confirmation

Context menu → `GET .../confirm_delete` (rendered into the
`delete-dialog` Turbo Frame, a native `<dialog>`) → `DELETE`. The copy is
contents-aware (`DeleteConfirmable`). Failures go through
`WriteFailureHandling` (flash, or an in-frame re-render for frame requests).

## 5. Where things live

| Area | Files |
|---|---|
| Auth | `app/models/user.rb`, `app/controllers/users/registrations_controller.rb`, `app/views/devise/**`, `config/initializers/devise.rb`, `config/initializers/warden_logging.rb` |
| Registration guard | `config.x.registration_open` (`config/application.rb`, opened in `development.rb`) |
| Notes domain | `app/models/{folder,note}.rb`, `app/models/notes/**` (the Tiptap document validator), `app/models/block.rb` + `app/models/blocks/**` (legacy, kept for the discard step), `app/controllers/{folders,notes}_controller.rb`, `app/views/{folders,notes}/**` |
| Boards domain | `app/models/{board,column,task,label,task_label,checklist_item}.rb`, `app/controllers/{boards,columns,tasks,labels}_controller.rb`, `app/views/{boards,columns,tasks,labels}/**` |
| Ordering | `app/models/concerns/positionable.rb`, `app/controllers/concerns/position_retryable.rb`, `app/javascript/controllers/sortable_controller.js` |
| Shared UI | `app/views/layouts/application.html.erb`, `app/views/shared/{_sidebar,_settings_dialog,_context_menu}`, `app/views/delete_confirmations/_dialog`, `app/views/icons/*` (inline SVG via `icon()` helper) |
| Theming | `app/models/theming/preference.rb`, `app/controllers/concerns/themeable.rb`, `app/assets/stylesheets/theme.css`, `theme_controller.js` |
| Styles | `app/assets/stylesheets/*.css`: `theme`, `application`, `auth`, `sidebar`, `notes_crud`, `note_editor`, `board_view`, `task_detail`, `settings` |
| Logging | `app/lib/log.rb`, `app/lib/json_log_formatter.rb` |
| Specs | `spec/models`, `spec/requests`, `spec/system` (headless Chrome), `spec/factories`, `spec/support` |
| Specs of record | `openspec/specs/*/spec.md`; delivered changes in `openspec/changes/archive/`; in-flight work in `odd/tasks/` |

## 6. Key design decisions

- **Hotwire only.** HTML over the wire; Turbo Frames for in-place editing,
  Turbo Streams for multi-target updates, Stimulus for small behaviors. No
  client-side state store. The note editor is the one rich-text surface:
  Tiptap/ProseMirror vendored through the importmap (no build step), storing
  validated JSON on `notes.body`.
- **Server-rendered theme.** The `theme` cookie (`light`, `dark` or `warm`)
  and `theme_intensity` (`soft`, `medium` or `strong`, used by the warm theme)
  are read on every request by `Themeable` → `Theming::Preference`, and the
  layout emits `data-theme` and `data-theme-intensity` on `<html>`, so the
  first paint is correct (no flash). CSS custom properties hold the color
  tokens; `prefers-color-scheme` is the fallback, and every OS dark mode rule
  excludes the warm theme.
- **One validated document per note.** `notes.body` is a Tiptap/ProseMirror
  JSON document; `Notes::Document` allowlists every node type, mark,
  attribute and parent/child relation, so a hand-crafted document can never
  reach the database (a rejected save answers 422 and changes nothing).
- **Legacy blocks, table kept.** The old per-block note UI (typed JSONB
  `blocks.content`, drag handles, click-to-edit frames) was removed by the
  continuous editor. The table and the `Block` model remain, empty in
  development; dropping them is a separate migration (backup first), and any
  production rows need the owner-confirmed discard step first.
- **Denormalized ownership.** `user_id` on every table but the `task_labels`
  join (and `board_id` on tasks) keeps authorization scoping and the sidebar queries join-free.
- **Positions are first-class.** One concern owns ordering; the database
  enforces uniqueness; concurrent inserts are retried.
- **Sortable/Turbo lists keep only tagged children.** Anything inside a list
  managed by `sortable_controller` or a Turbo Stream must carry the expected
  `data-id`; decorative content (such as empty-state hints) is therefore done
  in CSS (`:has()` + `::after`) instead of extra DOM nodes.
- **Registration is closed by default.** The route and views exist but the
  controller rejects sign-up unless `config.x.registration_open` is true
  (development only). A development-only seed user is created by `db:seed`.
- **Observability and safety nets.** Structured `Log.*` calls at decision
  points, Warden hooks for auth events, Bullet failing tests on N+1.
