# Proposal: Boards Core (Boards, Columns, Tasks — Kanban CRUD)

## Intent

`notes-core` shipped the Notion-style notes half of the product and left a TABLEROS
placeholder in the sidebar. This change ships the second planned feature: the Trello-style
Kanban domain (Board → Column → Task) and turns the placeholder into a real board list.
Success = a user creates a board (seeded with 3 starter columns), adds/renames/deletes
columns and task cards, opens a task in a detail modal, and moves a task between columns by
changing its Column field — all without drag-and-drop.

## Scope

### In Scope
- **Data model**: `Board` (belongs_to user, has_many columns), `Column` (belongs_to board, `position` int, has_many tasks), `Task` (belongs_to column, `name`, `description` text, `position` int). Denormalized `user_id` on all children for scoped lookup (Folder/Note/Block pattern).
- **Board view** (Screen 3): render columns left-to-right in `position` order, each with task cards in `position` order + count badge; "+ Agregar columna" and per-column "+ Agregar tarjeta" (name-only fast path) append-only.
- **Task Detail modal** (Screen 4): edit name/description, and a Column `<select>` of the board's columns — saving reassigns the task's column (the deferred-drag substitute). Footer "Eliminar tarea".
- **Boards CRUD** (§8): inline board create under TABLEROS ("Nuevo tablero", empty→"Tablero sin título", seeded 3 columns); Context Menu (Renombrar/Eliminar) on board/column/task; contents-aware Delete Confirmation Dialog (extend notes-core's generic dialog to Board/Column/Task).
- **Sidebar**: replace `_tableros_placeholder` with a real board list mirroring the Folders pattern.

### Out of Scope
- **Drag-and-drop reordering of columns and drag-of-tasks-between-columns → deferred "drag-and-drop fast-follow" change** (will cover notes blocks AND kanban in one pass).
- Column-level completion status / done flag — completion is column-based convention only, no boolean/enum on Task.
- Optimistic locking / concurrent multi-tab edit resolution — deferred for consistency with notes-core.
- Labels, due dates, assignees, board sharing.

## Capabilities

### New Capabilities
- `boards-data-model`: Board/Column/Task schema, associations, `position` ordering, user scoping.
- `board-view`: kanban render (columns + task cards in position order), append-only column/task creation.
- `task-detail`: task detail modal — edit name/description, move task via Column select, delete.
- `boards-crud`: board/column/task inline create, rename, context menu, contents-aware delete confirmation.

### Modified Capabilities
- `app-shell`: TABLEROS region renders the real board list instead of the empty placeholder.

## Approach

Rails-idiomatic, Hotwire-first, Strict TDD (RSpec). Three migrations + user-scoped models with
validations. Board seeding of 3 columns via a PORO/model callback (soft default, user can empty).
Board view and task cards render via Turbo Frames; inline create/rename reuse existing
`inline_edit`, `popover`, `dialog`, `collapse` Stimulus controllers — no new controllers unless
forced. Column move = a standard modal form update on `task.column_id`. `Log.*` structured logging
at create/move/delete decision points, each with a spec. FactoryBot factories; Bullet N+1 raise in test.

## Affected Areas

| Area | Impact | Description |
|------|--------|-------------|
| `db/migrate/*`, `app/models/{board,column,task}.rb` | New | Schema + models |
| `app/controllers/{boards,columns,tasks}_controller.rb` | New | CRUD + task-move endpoints |
| `app/views/shared/_tableros_placeholder.html.erb` | Removed | Replaced by real board list partial |
| `app/views/{boards,columns,tasks}/**`, partials | New | Board view, task card, task modal, dialog |
| `app/views/layouts/application.html.erb` / sidebar partials | Modified | Mount real board list |
| `config/routes.rb` | Modified | Nested board/column/task routes |

## Risks

| Risk | Likelihood | Mitigation |
|------|------------|------------|
| Large surface exceeds 400-line PR budget | High | Defer chaining to sdd-tasks; slice data-model → board-view → task-modal → CRUD |
| Column `<select>` move creates orphan/cross-board reassignment | Med | Scope select to board's own columns; validate `column_id` belongs to same board |
| Cascade delete (board→columns→tasks) data loss | Med | `dependent: :destroy`, contents-aware confirmation copy, request specs |
| Duplicating notes CRUD UI instead of reusing controllers | Med | Explicit reuse of `inline_edit`/`popover`/`dialog`/`collapse` |

## Rollback Plan

Feature is additive behind new routes. Rollback = revert the change's PR(s), restore the
`_tableros_placeholder` partial, and run `rails db:rollback` for the three migrations. No
notes/auth/theming behavior is touched.

## Dependencies

- Archived `notes-core` on `main`: generic Delete Confirmation Dialog, `inline_edit`/`popover`/`dialog`/`collapse` Stimulus controllers, sidebar Folders pattern, CSS-Grid `:has()` reflow, `Log.*` helper, `icon()` helper, denormalized-`user_id` scoping pattern.
- Design source of truth: `docs/design-brief.md` Screens 3/4, §6/§8 (interaction patterns, ~lines 123-235).

## Success Criteria

- [ ] User creates a board inline under TABLEROS; it seeds with To Do / In Progress / Done and can be emptied to zero columns.
- [ ] Columns and task cards create (append), rename, and delete; deleting a non-empty board/column shows cascade copy and cascades.
- [ ] Board view renders columns and task cards in `position` order with count badges.
- [ ] Opening a task shows the detail modal; changing its Column and saving moves the task; "Eliminar tarea" deletes it.
- [ ] TABLEROS shows the real board list (placeholder removed) and still collapses/reflows via `:has()`.
- [ ] All behavior covered by RSpec model + request + system specs (Strict TDD); Bullet N+1 clean.
</content>
</invoke>
