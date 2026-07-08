# Design: Notes Core (Folders, Notes, Block Editor)

## Technical Approach

Rails-idiomatic, Hotwire-first, Strict TDD. Three migrations + three ActiveRecord models with
user-scoped associations, plus per-type JSONB content validated by POROs (`Blocks::Content::*`)
to keep shape logic out of the model (extends the `Theming::Preference` PORO + concern discipline
from `initial-rails-scaffold`, per Engram #48). Sidebar and editor render through Turbo Frames/Streams;
a handful of small, reusable Stimulus controllers (`collapse`, `popover`, `inline_edit`, `autosave`,
`dialog`) drive interaction with **no JS layout math** — the grid reflows via CSS `:has()`. Reuses the
`icon()` helper, `--color-*` tokens, and the inline-error pattern from `auth-views-restyle`. No new tokens.

## Architecture Decisions

| # | Decision | Choice | Rejected | Rationale |
|---|----------|--------|----------|-----------|
| 1 | User scoping / FK placement | Denormalize `user_id` on **all three** tables | Derive via `block.note.folder.user` | Authz is a scoped lookup `current_user.blocks.find(id)` — one indexed WHERE, no 2-level join on every autosave/edit. Ownership never transfers, so `user_id` is write-once (set via `before_validation` from parent). Pundit-less, idiomatic Rails scoping. |
| 2 | Block type column | Column named `block_type` (enum), exposed API-side as the block's type | Column `type` | `type` triggers Rails STI. `block_type` avoids the collision while keeping the enum. |
| 3 | Block content storage | Single `jsonb content NOT NULL default {}`, shape validated per type by `Blocks::Content::*` PORO | Polymorphic per-type tables; text column | One table, cheap append/reorder; JSONB indexes available later. POROs make shape unit-testable in isolation without DB. |
| 4 | Sidebar reflow | `display:grid` + `:has()` template swap (Engram #35) | flex-grow, JS height recalc | Content-independent 50/50 split; collapse frees space for the sibling with zero JS math. |
| 5 | Block edit | Turbo Frame per block; `edit` loads a form partial into the frame; `autosave` Stimulus `requestSubmit()` on debounced blur | `data-turbo-submits-with` | blur is not a native submit trigger and we must debounce + skip no-op/blank saves. A tiny Stimulus controller is the idiomatic Hotwire answer; the button label helper cannot fire on blur. |
| 6 | Block partial dispatch | One `_show`/`_form` partial per type under `blocks/{type}/` | Single partial with `case` | Table (grid) vs checklist (checkbox rows) markup genuinely diverges; small per-type partials stay testable, edit forms mirror show partials 1:1. |
| 7 | Menus + dialog (no existing modal infra) | Reusable `popover` (type picker + context menu) and native `<dialog>` via `dialog` controller | JS modal library | `<dialog>.showModal()` gives focus-trap + backdrop + Escape for free, accessible, zero deps. |

## Data Flow

    click-to-edit:  block frame ──edit──▸ form partial (in frame)
                          ▲                     │ blur → autosave.requestSubmit (PATCH)
                          └── show partial ◀── blocks#update (200 → replace frame | 422 → re-render form w/ inline error)

    inline create:  "+" ──▸ inline_edit form ──Enter(POST)──▸ folders#create ──▸ turbo_stream.append row
    delete:         menu ──▸ <dialog src=confirm> (server computes cascade count) ──Eliminar(DELETE)──▸ turbo_stream.remove row + close

## Interfaces / Contracts

Migrations (columns · indexes · FKs):

- **folders**: `user_id`(refs,null:false,FK) · `name`(string,null:false) · `position`(int,null:false,default:0) · timestamps · index `[user_id, position]`.
- **notes**: `folder_id`(refs,null:false,FK) · `user_id`(refs,null:false,FK,denorm) · `title`(string,null:false) · `font_family`(int,null:false,default:0) · `position`(int,null:false,default:0) · timestamps · index `[folder_id, position]`, `user_id`.
- **blocks**: `note_id`(refs,null:false,FK) · `user_id`(refs,null:false,FK,denorm) · `block_type`(int,null:false) · `position`(int,null:false) · `content`(jsonb,null:false,default:`{}`) · timestamps · index `[note_id, position]`, `user_id`.

Models:

```ruby
class Folder < ApplicationRecord
  belongs_to :user
  has_many :notes, -> { order(:position) }, dependent: :destroy
  validates :name, presence: true
  before_validation { self.name = "Sin título" if name.blank? }
end

class Note < ApplicationRecord
  belongs_to :folder
  belongs_to :user            # denormalized; set from folder
  has_many :blocks, -> { order(:position) }, dependent: :destroy
  enum :font_family, { sans: 0, serif: 1, mono: 2 }, default: :sans
  before_validation { self.user ||= folder&.user; self.title = "Sin título" if title.blank? }
end

class Block < ApplicationRecord
  belongs_to :note
  belongs_to :user            # denormalized; set from note
  enum :block_type, { paragraph: 0, heading: 1, checklist: 2, bulleted_list: 3, table: 4 }
  validate  { errors.merge!(Blocks::Content.for(self).errors) }   # PORO per-type shape validation
  before_validation { self.user ||= note&.user }
end
```

JSONB `content` shapes (validated on write by `Blocks::Content::{Paragraph,Heading,Checklist,BulletedList,Table}`):

```jsonc
paragraph|heading: { "text": "…" }
bulleted_list:     { "items": ["…", "…"] }
checklist:         { "items": [ { "text": "…", "checked": false } ] }
table:             { "columns": ["Col 1","Col 2","Col 3"],       // fixed length N
                     "rows":    [ ["a","b","c"], ["d","e","f"] ] } // each row.length == columns.length, plain-text cells
```

Routes (deep-nest only for create, shallow for members):

```ruby
resources :folders, only: %i[create update destroy] do
  resources :notes, only: %i[create], shallow: true
  member { get :confirm_delete }        # renders <dialog> frame w/ cascade count
end
resources :notes, only: %i[show update destroy] do
  resources :blocks, only: %i[create update destroy], shallow: true
  member { get :confirm_delete }
end
resources :blocks, only: %i[edit]        # click-to-edit form (member, shallow)
root to: "notes#index"                    # App Shell replaces home#index placeholder
```

Sidebar grid CSS (real rules):

```css
.sidebar-middle { display: grid; grid-template-rows: 1fr 1fr; min-height: 0; overflow: hidden; }
.sidebar-section { display: grid; grid-template-rows: auto 1fr; min-height: 0; overflow-y: auto; }
.sidebar-section.collapsed { overflow: hidden; grid-template-rows: auto; }
.sidebar-section.collapsed .sidebar-section__body { display: none; }
.sidebar-middle:has(.notas.collapsed):not(:has(.tableros.collapsed)) { grid-template-rows: auto 1fr; }
.sidebar-middle:has(.tableros.collapsed):not(:has(.notas.collapsed)) { grid-template-rows: 1fr auto; }
.sidebar-middle:has(.notas.collapsed):has(.tableros.collapsed)       { grid-template-rows: auto auto; }
```

`collapse` controller only toggles `.collapsed` on the section (and rotates the chevron); the grid reacts on its own.
Tree: `folders/_folder` partial per row (chevron + name + hover `plus`/`more-horizontal`); expanded folders render nested `notes/_note` rows (eager-rendered, visibility toggled by the same `collapse` controller so CRUD/autosave hit live DOM). TABLEROS = static overline + chevron + muted "No hay tableros todavía", no controller.

Controllers respond to `turbo_stream`: `folders#create/notes#create` → `append` row (+ `notes#create` also `update "#main-panel"` with the editor, no full nav); `update` → `replace` row; `destroy` → `remove` row + close dialog. `confirm_delete` computes `@children_count = folder.notes.count` (0 for notes → leaf copy) and renders one shared `delete_confirmations/_dialog`.

## Testing Strategy

| Layer | What | Approach |
|-------|------|----------|
| Unit | Model validations, enums, `Sin título` fallback, denorm `user_id` backfill; `Blocks::Content::*` shape validation (incl. table row/col length) | RSpec model + PORO specs, no request |
| Request | folders/notes/blocks CRUD, Turbo Stream responses, 422 inline error, `current_user`-scoped authz (404 on other users' records), cascade count | Request specs |
| System | Inline create/rename, collapse reflow, click-to-edit autosave-on-blur (all 5 types), delete confirmation cascade copy | Capybara system specs |

## Migration / Rollout

Additive behind new routes; replaces the `home#index` placeholder root with `notes#index`. Rollback = revert PR(s) + `rails db:rollback STEP=3`. No auth/theming behavior touched.

## Work-Unit Boundaries (input for sdd-tasks)

Linear dependency chain; each a deliverable PR slice near/under the 400-line budget (overall risk **High**):

1. **WU1 notes-data-model** — 3 migrations + models + `Blocks::Content::*` POROs + unit specs. No UI.
2. **WU2 app-shell (shell only)** — layout mount, sidebar grid `:has()` CSS, `collapse` controller, folder/note tree render, TABLEROS placeholder, main-panel empty state. Depends WU1.
3. **WU3 note-editor (read-only)** — `notes#show`, 5 `blocks/{type}/_show` partials, position order, `font_family` application. Depends WU1+WU2.
4. **WU4 block CRUD** — type picker (`popover`), `create`, click-to-edit Turbo Frame + `autosave`, per-type `_form`, inline 422 errors. Depends WU3.
5. **WU5 folder/note CRUD** — inline create/rename (`inline_edit`), context menu (`popover`), delete `<dialog>` + cascade count. Shares `popover`/`inline_edit` with WU4; sequence after WU4 so shared controllers land once. Depends WU2.

Shape: `WU1 → WU2 → WU3 → WU4 → WU5`. Shared Stimulus controllers (`popover`, `inline_edit`) introduced in WU4, reused in WU5 — tasks phase should not duplicate them.

## Open Questions

- [ ] `notes#index` empty state when the user has zero folders — render just the empty main panel + empty NOTAS, confirmed acceptable (no seed).
- [ ] Table add/remove row/column UI is out of scope for this change (fixed initial 3×2 on create); confirm deferral with product.
