# Design: Boards Core (Boards, Columns, Tasks — Kanban CRUD)

## Technical Approach

Rails-idiomatic, Hotwire-first, Strict TDD — the exact discipline of archived `notes-core`. Three
migrations + three user-scoped ActiveRecord models (Board → Column → Task) with **denormalized
`user_id` on every table** (and denormalized `board_id` on Task) so authz stays a single scoped
lookup, mirroring `Block`. Append-only `position` logic — copied 3× if left inline — is instead
extracted into a new `Positionable` model concern and applied to Column, Task, **and** a retrofitted
`Block` (this is the third consumer; the copy-paste tipping point). Board view and Task Detail modal
render through Turbo Frames/Streams; interaction reuses the existing `collapse`, `popover`,
`inline_edit`, `dialog` Stimulus controllers with **zero new controllers**. Grid/layout unchanged —
the sidebar `_tableros_placeholder` is swapped for a real board-list partial following the Folders
pattern, no CSS touched. Reuses `icon()`, `--color-*` tokens, `Log.*`, `SidebarNavigable`,
`DeleteConfirmable`, `WriteFailureHandling`.

## Architecture Decisions

| # | Decision | Choice | Rejected | Rationale |
|---|----------|--------|----------|-----------|
| 1 | Task scoping / FK placement | Denormalize **both** `user_id` and `board_id` on Task (and `user_id` on Column) | `task.column.board.user` 3-level derive; nested `current_user.boards.find(b).columns.find(c).tasks.find(t)` | Task is 2 levels below User. `current_user.tasks.find(id)` = one indexed WHERE, no 3-way join per edit/move — same win `Block` took at 1 level. `board_id` also makes the cross-board move guard a direct `@task.board.columns.find`. Ownership never transfers → both are write-once, set via `before_validation` from the parent. |
| 2 | Append-only `position` | Extract `Positionable` concern (`positioned_within :parent`); apply to Column (scope `board`), Task (scope `column`), retrofit Block (scope `note`) | Triple-copy `assign_next_position` inline | Block already carries the logic; Column + Task would be copies #2 and #3 — the DRY tipping point. Concern generates the `before_validation`, `(parent_id, position)` uniqueness validation, and `next_position_for_*`. **Divergence from notes-core** (which kept it inline in Block) — justified: retrofit is covered by Block's existing full spec suite, so regression is caught, and one source of truth prevents the three from drifting. |
| 3 | Completion state | No `status`/`done` column on Task — completion is column membership | boolean/enum flag + migration | Column-based convention per proposal; keeps Task minimal, avoids a redundant source of truth. |
| 4 | Column move | `TasksController#update` accepts `column_id`; validated via `@task.board.columns.find(column_id)` (404 on foreign column), then `position = nil` so `Positionable` re-appends in the target column | `task.update(column_id:)` unscoped; `board.columns.exists?` boolean check | `.find` through the task's own board rejects a crafted cross-board `column_id` with `RecordNotFound` (→404), the same scoped-lookup guard used everywhere else — no separate validator. Nulling position moves the card to the end of its new column deterministically. |
| 5 | Task Detail modal | Reuse `dialog` controller's native `<dialog>` + a plain Turbo Frame form; explicit Save (PATCH), no autosave | New modal controller; `autosave` reuse | Brief calls for explicit Save, not blur-autosave — `<dialog>.showModal()` already gives focus-trap/backdrop/Escape. `TasksController#show` loads the form into the dialog frame, exactly as `Block#edit` loaded its frame. **Zero new Stimulus controllers.** |
| 6 | Default columns | `Board after_create` seeds "To Do / In Progress / Done" (positions 0-2) | PORO service; DB trigger | Soft default the user can empty; a model callback is the smallest idiomatic hook and keeps seeding transactional with board creation. |
| 7 | Model/table name `Column` | Keep domain name `Column`/`columns`; `has_many :columns` is an **instance** association, so it does not collide with AR's class-level `.columns` reflection | Rename to `BoardColumn` | Instance vs class method — no collision (unlike Block's `type`/`Relation#table` cases). Verified in the data-model PR; fallback `BoardColumn` if AR internals surprise us. |

## Data Flow

    board open:   sidebar board row ──(GET board_path)──▸ boards#show ──▸ turbo update #main-panel (kanban)
    task open:    task card ──(GET task_path)──▸ tasks#show ──▸ <dialog> frame w/ edit form + Column <select>
    task move:    modal Save ──PATCH column_id──▸ tasks#update → board.columns.find (404 if foreign)
                                                → position=nil → re-append → turbo replace card + close dialog
    append create: "+ Agregar columna/tarjeta" ──inline_edit POST──▸ columns#create / tasks#create → stream append
    delete:       context menu ──▸ <dialog src=confirm_delete> (server cascade count) ──DELETE──▸ remove + close

## Interfaces / Contracts

Migrations (columns · indexes · FKs):

- **boards**: `user_id`(refs,null:false,FK) · `name`(string,null:false) · `position`(int,null:false,default:0) · timestamps · index `[user_id, position]`.
- **columns**: `board_id`(refs,null:false,FK) · `user_id`(refs,null:false,FK,denorm) · `name`(string,null:false) · `position`(int,null:false) · timestamps · index `[board_id, position]` UNIQUE, `user_id`.
- **tasks**: `column_id`(refs,null:false,FK) · `board_id`(refs,null:false,FK,denorm) · `user_id`(refs,null:false,FK,denorm) · `name`(string,null:false) · `description`(text) · `position`(int,null:false) · timestamps · index `[column_id, position]` UNIQUE, `board_id`, `user_id`.

Models:

```ruby
module Positionable                       # app/models/concerns/positionable.rb
  extend ActiveSupport::Concern
  class_methods do
    def positioned_within(parent)         # e.g. positioned_within :board
      validates :position, uniqueness: { scope: :"#{parent}_id" }
      before_validation { self.position ||= (send(parent)&.public_send(model_name.collection)&.maximum(:position).to_i.then { |m| send(parent) ? m + (send(parent).public_send(model_name.collection).exists? ? 1 : 0) : 0 }) }
    end
  end
end

class Board < ApplicationRecord
  belongs_to :user
  has_many :columns, -> { order(:position) }, dependent: :destroy, inverse_of: :board
  validates :name, presence: true
  before_validation { self.name = 'Sin título' if name.blank? }
  after_create { %w[To\ Do In\ Progress Done].each { |n| columns.create!(name: n) } }
end

class Column < ApplicationRecord         # table: columns
  belongs_to :board
  belongs_to :user                       # denormalized, from board
  has_many :tasks, -> { order(:position) }, dependent: :destroy, inverse_of: :column
  positioned_within :board
  validates :name, presence: true
  before_validation { self.user ||= board&.user; self.name = 'Sin título' if name.blank? }
end

class Task < ApplicationRecord
  belongs_to :column
  belongs_to :board                      # denormalized, from column
  belongs_to :user                       # denormalized, from column
  positioned_within :column
  validates :name, presence: true
  before_validation { self.board ||= column&.board; self.user ||= column&.user; self.name = 'Sin título' if name.blank? }
end
```

> The `Positionable` before_validation above is schematic; the concrete concern reuses Block's exact `next_position_for(parent)` shape (`(parent.children.maximum(:position) || -1) + 1`) and the `save_with_position_retry` controller helper is likewise extracted/shared for concurrent-insert `RecordNotUnique` recovery.

Routes (deep-nest for create, shallow for members):

```ruby
resources :boards, only: %i[show create update destroy] do
  resources :columns, only: [:create], shallow: true
  member { get :confirm_delete }
end
resources :columns, only: %i[update destroy] do
  resources :tasks, only: [:create], shallow: true
  member { get :confirm_delete }
end
resources :tasks, only: %i[show update destroy] do
  member { get :confirm_delete }
end
```

Controllers (mirror Folders/Notes/Blocks): `BoardsController` show/create/update/destroy/confirm_delete;
`ColumnsController` create/update/destroy/confirm_delete; `TasksController` show/create/update/destroy/confirm_delete.
`SidebarNavigable` extended with `@sidebar_boards = current_user.boards.order(:position)` (flat — no nested
render in the sidebar, so no `.includes` needed, unlike Folders). `boards#show` eager-loads
`current_user.boards.includes(columns: :tasks).find(id)` for the kanban's nested render. Cross-board move
rejection, delete confirmation, and validation failures each get a `Log.*` call + spec (notes-core call sites).

Views: `boards/_board.html.erb` (sidebar row — inline_edit + popover context menu + link to board, no
collapse/nested body, simpler than Folder); `boards/show` (kanban: columns in position order, task cards,
count badge); `columns/_column`, `tasks/_task` (card), `tasks/show` (dialog form + Column `<select>`);
reuse shared `delete_confirmations/_dialog` and `shared/_context_menu`.

## Testing Strategy

| Layer | What | Approach |
|-------|------|----------|
| Unit | Associations, denorm `user_id`/`board_id` backfill, `Sin título` fallbacks, `Positionable` append/uniqueness (all 3 models + Block regression), `after_create` 3-column seed | RSpec model specs |
| Request | Boards/Columns/Tasks CRUD, Turbo Stream responses, `current_user` scoping (404 cross-user), **cross-board `column_id` move rejected (404)**, cascade counts, `Log.*` emissions | Request specs |
| System | Inline board create/rename, kanban render + count badges, append column/card, Task modal edit + Column-select move, contents-aware delete cascade, TABLEROS `:has()` reflow still works | Capybara system specs |
| Perf | `boards#show` nested Board→Columns→Tasks render (PR2's N+1 risk, same shape as sidebar tree) | Bullet raise-on-N+1 + regression spec asserting eager load |

## Migration / Rollout

Additive behind new `boards/columns/tasks` routes; replaces `shared/_tableros_placeholder` with the real
board list. Rollback = revert PR(s) + `rails db:rollback STEP=3` + restore placeholder partial. No
notes/auth/theming behavior touched. `Block` retrofit to `Positionable` is behaviour-preserving (guarded
by Block's existing specs).

## Work-Unit Boundaries (best-guess input for sdd-tasks)

Linear chain; feature smaller than notes-core → **4 PRs** (not 5). `400-line budget risk: High` — confirm via
sdd-tasks' authoritative forecast.

1. **WU1 boards-data-model** — 3 migrations + models + `Positionable` concern + Block retrofit + `after_create` seed + factories + unit specs. No UI.
2. **WU2 board-view** — `boards#show` kanban render (eager-loaded + N+1 spec), sidebar board list replacing placeholder (read-only nav, `SidebarNavigable`), append-only `columns#create`/`tasks#create` ("+ Agregar columna/tarjeta"). Depends WU1.
3. **WU3 task-detail** — `tasks#show` (`<dialog>` form + Column `<select>`), `tasks#update` (edit + cross-board-guarded move), `tasks#destroy` + `confirm_delete`. Depends WU2.
4. **WU4 boards-crud** — board inline create/rename (`inline_edit`), context menus (`popover`) for board/column, `columns#update/destroy`, `boards#update/destroy`, contents-aware delete `<dialog>` (Board/Column). Depends WU2 (parallelizable with WU3).

Shape: `WU1 → WU2 → {WU3, WU4}`. Shared Stimulus controllers already exist (notes-core) — tasks phase must NOT recreate them.

## Open Questions

- [ ] Confirm `Column`/`columns` table name causes no AR reflection collision in the data-model PR (fallback: `BoardColumn`); low risk.
- [ ] Empty-board state (0 columns after user deletes all) — render kanban with just the "+ Agregar columna" affordance; confirm acceptable (parallels notes zero-folder empty state).
