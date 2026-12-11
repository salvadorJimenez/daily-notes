# Architecture

Daily Todo List is a server-rendered Rails 8 application: a Notion-style notes
editor (Folder → Note → Block) and a Trello-style kanban (Board → Column →
Task) behind Devise authentication. The browser is driven by Hotwire (Turbo
+ Stimulus); there is no SPA, no separate frontend and no JS build step.

## 1. Stack at a glance

| Layer | Technology |
|---|---|
| Runtime | Ruby 3.4.13, Rails 8.1.4.1, Puma (Thruster/Kamal for deployment) |
| Database | PostgreSQL (`jsonb` for block content) |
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
    ST[Stimulus controllers<br/>autosave · collapse · dialog · inline_edit<br/>popover · sortable · theme · password_visibility]
  end

  subgraph Rails["Rails application"]
    direction TB
    AC[ApplicationController<br/>authenticate_user! · Themeable · SidebarNavigable]
    subgraph Controllers
      NC[Notes / Folders / Blocks]
      BC[Boards / Columns / Tasks]
      DV[Devise + Users::RegistrationsController]
    end
    subgraph Concerns["Controller concerns"]
      WF[WriteFailureHandling]
      DC[DeleteConfirmable]
      PR[PositionRetryable]
    end
    subgraph Domain["Models and POROs"]
      M1[User · Folder · Note · Block]
      M2[Board · Column · Task]
      PO[Positionable concern]
      BCt[Blocks::Content::*<br/>per-type JSONB validators]
      TP[Theming::Preference]
    end
    V[Views: layouts · shared sidebar · per-resource partials<br/>blocks/type · delete_confirmations · icons]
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

Every table carries `user_id`, so ownership checks never need a join. Ordered
children share `Positionable` and are protected by unique `(parent_id, position)`
indexes.

```mermaid
erDiagram
  USERS ||--o{ FOLDERS : owns
  USERS ||--o{ NOTES : owns
  USERS ||--o{ BLOCKS : owns
  USERS ||--o{ BOARDS : owns
  USERS ||--o{ COLUMNS : owns
  USERS ||--o{ TASKS : owns
  FOLDERS ||--o{ NOTES : contains
  NOTES ||--o{ BLOCKS : "ordered blocks"
  BOARDS ||--o{ COLUMNS : "ordered columns"
  COLUMNS ||--o{ TASKS : "ordered tasks"
  BOARDS ||--o{ TASKS : "denormalized board_id"

  BLOCKS {
    string block_type "paragraph heading checklist bulleted_list table"
    jsonb content "shape validated per type"
    int position
  }
  NOTES {
    string title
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
    int position
  }
```

Notes always live inside a folder (`notes.folder_id` is `NOT NULL`). Deleting a
parent destroys its children (`dependent: :destroy`).

## 4. Request flows

### Editing a block (click-to-edit, autosave)

```mermaid
sequenceDiagram
  participant U as User
  participant T as Turbo Frame (block)
  participant C as BlocksController
  participant V as Blocks::Content::*
  participant DB as PostgreSQL
  U->>T: click paragraph
  T->>C: GET /blocks/:id/edit
  C-->>T: blocks/paragraph/_form (inside the same frame)
  U->>T: type, then blur (autosave_controller, 300 ms)
  T->>C: PATCH /blocks/:id
  C->>V: validate content shape for block_type
  V-->>C: valid / errors
  C->>DB: UPDATE blocks SET content
  C-->>T: blocks/paragraph/_show (frame swapped, or 422 + form with error)
```

### Reordering (blocks, columns, tasks)

`sortable_controller.js` (native HTML5 drag-and-drop) sends
`PATCH .../reorder` (or `PATCH /tasks/:id/move` across columns). The server
renumbers the whole sibling scope with `Positionable#reposition_scope!`
(two-phase renumber under a row lock). `PositionRetryable` retries a create
once when two concurrent inserts compute the same next position.

### Sidebar rendering and navigation

`SidebarNavigable` preloads the user's folders (with notes) and boards once per
request so the persistent sidebar (`shared/_sidebar`) renders without N+1
queries. Opening a note is a normal page visit; the sidebar is re-rendered
server-side each time (the current note's folder is rendered open). The
sidebar search box is an in-place filter, not a dropdown: `GET /search?q=`
answers JSON `{"note_ids": [...], "short": true|false}` (title OR block
string values, scoped to the current user) and the `search` Stimulus
controller hides every note/folder row not in the id set, restoring the full
tree when the query is cleared.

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
| Notes domain | `app/models/{folder,note,block}.rb`, `app/models/blocks/content/*`, `app/controllers/{folders,notes,blocks}_controller.rb`, `app/views/{folders,notes,blocks}/**` |
| Boards domain | `app/models/{board,column,task}.rb`, `app/controllers/{boards,columns,tasks}_controller.rb`, `app/views/{boards,columns,tasks}/**` |
| Ordering | `app/models/concerns/positionable.rb`, `app/controllers/concerns/position_retryable.rb`, `app/javascript/controllers/sortable_controller.js` |
| Shared UI | `app/views/layouts/application.html.erb`, `app/views/shared/{_sidebar,_context_menu}`, `app/views/delete_confirmations/_dialog`, `app/views/icons/*` (inline SVG via `icon()` helper) |
| Theming | `app/models/theming/preference.rb`, `app/controllers/concerns/themeable.rb`, `app/assets/stylesheets/theme.css`, `theme_controller.js` |
| Styles | `app/assets/stylesheets/*.css`: `theme`, `application`, `auth`, `sidebar`, `notes_crud`, `note_editor`, `board_view`, `task_detail` |
| Logging | `app/lib/log.rb`, `app/lib/json_log_formatter.rb` |
| Specs | `spec/models`, `spec/requests`, `spec/system` (headless Chrome), `spec/factories`, `spec/support` |
| Specs of record | `openspec/specs/*/spec.md`; delivered changes in `openspec/changes/archive/`; in-flight work in `odd/tasks/` |

## 6. Key design decisions

- **Hotwire only.** HTML over the wire; Turbo Frames for in-place editing,
  Turbo Streams for multi-target updates, Stimulus for small behaviors. No
  client-side state store.
- **Server-rendered theme.** The `theme` cookie is read on every request by
  `Themeable` → `Theming::Preference`, and the layout emits `data-theme` on
  `<html>`, so the first paint is correct (no flash). CSS custom properties
  hold the color tokens; `prefers-color-scheme` is the fallback.
- **Typed JSONB blocks.** `blocks.content` is validated by one PORO per
  `block_type` (`Blocks::Content::*`), keeping the table schemaless without
  letting malformed content in.
- **Denormalized ownership.** `user_id` on every table (and `board_id` on
  tasks) keeps authorization scoping and the sidebar queries join-free.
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
