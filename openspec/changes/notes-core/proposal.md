# Proposal: Notes Core (Folders, Notes, Block Editor)

## Intent

The two foundation changes (`initial-rails-scaffold`, `auth-views-restyle`) delivered a
themed, authenticated Rails shell but no product surface — a logged-in user lands on nothing
usable. This change ships the first real feature: the Notion-style notes domain (Folder → Note
→ Block) plus the persistent App Shell / Sidebar that makes the whole app navigable. Success =
a user can create folders and notes, open a note, and build/edit its blocks with autosave.

## Scope

### In Scope
- **Data model**: `Folder` (belongs_to user, has_many notes), `Note` (belongs_to folder, has_many blocks, `font_family` enum sans/serif/mono default sans), `Block` (belongs_to note, `type` enum paragraph/heading/checklist/bulleted_list/table, `position` int, `content` — JSONB for table, text/structured otherwise). All user-scoped.
- **App Shell / Sidebar** (Screen 1): full shell with collapsible NOTAS + TABLEROS regions via the CSS-Grid `:has()` reflow pattern (design-brief §5, Engram #35). NOTAS renders real Folder→Note data; TABLEROS is an empty placeholder (no Board model yet).
- **Note Editor** (Screen 2): renders blocks in `position` order; append-only block creation via "+ Agregar bloque" type picker.
- **Block editing**: click-to-edit — static render swaps to an inline form (textarea/input/structured for checklist + table cells), autosaves on blur via Turbo. No reorder UI.
- **CRUD** (§8): inline folder create (section "+", Enter, empty→"Sin título"); on-hover "+" on a folder row creates a note inside it and opens the editor; Context Menu (Renombrar/Eliminar) on folder + note rows; Delete Confirmation Dialog with contents-aware copy (folder cascade warning vs. plain leaf copy).

### Out of Scope
- Board/Column/Task models and TABLEROS real data → `boards-core` (next change).
- Drag-and-drop reordering of blocks → deferred fast-follow (SortableJS + Turbo Streams).
- Rich text within a block (bold/italic/links) — plain text/structured only.
- Nested folder hierarchy (decided flat, one level); note sharing/collaboration.

## Capabilities

### New Capabilities
- `notes-data-model`: Folder/Note/Block schema, associations, enums, JSONB table content, user scoping.
- `app-shell`: sidebar shell, collapsible NOTAS/TABLEROS grid reflow, main-panel empty state, TABLEROS placeholder.
- `note-editor`: block rendering in position order, append-only creation, click-to-edit autosave per type.
- `notes-crud`: folder/note inline create, rename, context menu, contents-aware delete confirmation.

### Modified Capabilities
- None.

## Approach

Rails-idiomatic, Hotwire-first, Strict TDD (RSpec). Three migrations + models with validations and
user-scoped associations. Sidebar and editor rendered via Turbo Frames/Streams; Stimulus toggles
`.collapsed` (grid reacts via `:has()`, no JS height math). Block edit forms are Turbo Frame
swaps autosaving on blur. Table content is a JSONB rows/columns blob, plain-text cells. Reuse
existing `theming` tokens and Lucide `icon()` helper from the foundation changes.

## Affected Areas

| Area | Impact | Description |
|------|--------|-------------|
| `db/migrate/*`, `app/models/{folder,note,block}.rb` | New | Schema + models |
| `app/controllers/{folders,notes,blocks}_controller.rb` | New | CRUD + autosave endpoints |
| `app/views/layouts/application.html.erb` | Modified | Mount App Shell / Sidebar |
| `app/views/{folders,notes,blocks}/**`, partials | New | Sidebar, editor, block, dialog views |
| `app/javascript/controllers/*` | New | Collapse, inline-create, click-to-edit, autosave, context-menu |
| `config/routes.rb` | Modified | Nested folder/note/block routes |

## Risks

| Risk | Likelihood | Mitigation |
|------|------------|------------|
| Large surface exceeds 400-line PR budget | High | Defer chaining to sdd-tasks; slice by data-model → shell → editor → CRUD |
| Click-to-edit + autosave-on-blur race/lost focus | Med | Turbo Frame per block, debounce, RSpec system specs |
| JSONB table shape drift | Med | Fixed rows/columns schema, validated on write |
| `:has()` browser support | Low | Desktop-first, modern evergreen target |

## Rollback Plan

Feature is additive and behind new routes. Rollback = revert the change's PR(s) and run
`rails db:rollback` for the three migrations; no existing auth/theming behavior is touched.

## Dependencies

- Archived `initial-rails-scaffold` (Rails/Devise/PostgreSQL/theming) and `auth-views-restyle` (Auth Card, `icon()` helper) — both on `main`.
- Design source of truth: `docs/design-brief.md` §4/§5/§6/§8, Screens 1/2/10/11; Engram #35 (sidebar grid reflow).

## Success Criteria

- [ ] User creates a folder inline and a note inside it; note opens in the editor.
- [ ] Note renders its blocks in `position` order; new blocks append via the type picker.
- [ ] Clicking a block edits it inline and autosaves on blur (all 5 types).
- [ ] Folder/note rename + delete work; deleting a non-empty folder shows cascade copy and cascades.
- [ ] NOTAS/TABLEROS collapse and reflow correctly; TABLEROS shows an empty placeholder.
- [ ] All behavior covered by RSpec model + request + system specs (Strict TDD).
