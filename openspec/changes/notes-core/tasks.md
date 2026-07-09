# Tasks: Notes Core (Folders, Notes, Block Editor)

## Review Workload Forecast

| Field | Value |
|---|---|
| Estimated changed lines | ~2,000–2,500 total (5 units, ~400–550 each) |
| 400-line budget risk | High |
| Chained PRs recommended | Yes |
| Suggested split | PR1 WU1 → PR2 WU2 → PR3 WU3 → PR4 WU4 → PR5 WU5 |
| Delivery strategy | auto-chain |
| Chain strategy | feature-branch-chain |

Decision needed before apply: No — resolved to auto-chain / feature-branch-chain
Chained PRs recommended: Yes
Chain strategy: feature-branch-chain (tracker: `sdd/notes-core`; PR1: `sdd/notes-core-01-data-model`)
400-line budget risk: High

### Suggested Work Units

| Unit | Goal | Likely PR | Notes |
|---|---|---|---|
| 1 | notes-data-model: migrations, models, `Blocks::Content::*` POROs | PR 1 | base: main; ~450–550 lines; no UI |
| 2 | app-shell: sidebar grid, `collapse`, folder/note tree, TABLEROS placeholder | PR 2 | base: PR1 branch; ~350–450 lines; depends WU1 |
| 3 | note-editor (read-only): show partials, position order, title render | PR 3 | base: PR2 branch; ~350–450 lines; depends WU1+WU2 |
| 4 | block CRUD: type picker, forms, autosave, `popover`/`autosave` controllers | PR 4 | base: PR3 branch; ~500–600 lines; depends WU3 |
| 5 | folder/note CRUD: inline create/rename, delete dialog, `inline_edit`/`dialog` | PR 5 | base: PR2 or PR4 branch (reuses WU4 `popover`/`inline_edit`); ~400–500 lines; depends WU2 (+WU4 controllers) |

Ask user: chain strategy (stacked-to-main vs feature-branch-chain vs size-exception) before `sdd-apply`.

## Phase 1 — WU1 notes-data-model (spec: notes-data-model)

- [x] 1.1 [RED] `spec/models/folder_spec.rb` — name presence, `belongs_to :user`, `has_many :notes`, cascade destroy
- [x] 1.2 [GREEN] `db/migrate/*_create_folders.rb`, `app/models/folder.rb`
- [x] 1.3 [RED] `spec/models/note_spec.rb` — title presence, `font_family` enum default `sans`/rejects invalid, denorm `user_id` backfill from folder, cascade destroy blocks
- [x] 1.4 [GREEN] `db/migrate/*_create_notes.rb`, `app/models/note.rb`
- [x] 1.5 [RED] `spec/models/block_spec.rb` — `block_type` enum rejects invalid, `position` unique per note, new block appends at max+1, denorm `user_id` backfill from note
- [x] 1.6 [GREEN] `db/migrate/*_create_blocks.rb`, `app/models/block.rb`
- [x] 1.7 [RED] `spec/models/blocks/content_spec.rb` — shape validation for Paragraph/Heading/Checklist/BulletedList/Table (incl. table row/col length mismatch)
- [x] 1.8 [GREEN] `app/models/blocks/content.rb` (dispatcher) + `app/models/blocks/content/{paragraph,heading,checklist,bulleted_list,table}.rb`
- [x] 1.9 [REFACTOR] wire `Block#validate` to `Blocks::Content.for(self).errors`; full WU1 suite green

## Phase 2 — WU2 app-shell (spec: app-shell)

- [x] 2.1 [RED] `spec/requests/notes_spec.rb` — `GET /` renders empty NOTAS + centered main-panel empty state (zero folders)
- [x] 2.2 [GREEN] `root to: "notes#index"`; `app/controllers/notes_controller.rb#index`; `app/views/notes/index.html.erb`
- [x] 2.3 [RED] `spec/requests/notes_spec.rb` — NOTAS renders folder/note tree (expanded shows nested notes, collapsed hides them); TABLEROS placeholder, no error
- [x] 2.4 [GREEN] `app/views/layouts/application.html.erb` sidebar mount; `app/views/folders/_folder.html.erb`, `app/views/notes/_note.html.erb`, `app/views/shared/_tableros_placeholder.html.erb`
- [x] 2.5 [GREEN] sidebar grid CSS (`.sidebar-middle`/`.sidebar-section` + `:has()` reflow rules per design.md)
- [x] 2.6 [GREEN] `app/javascript/controllers/collapse_controller.js` (toggle `.collapsed` + chevron), register in `controllers/index.js`
- [x] 2.7 [RED+GREEN] `spec/system/app_shell_spec.rb` — 50/50 split both expanded; collapse-one grows sibling past 50%; both-collapsed headers-only; independent toggle; internal overflow scroll

## Phase 3 — WU3 note-editor read-only (spec: note-editor, partial)

- [x] 3.1 [RED] `spec/requests/notes_spec.rb` — `GET /notes/:id` renders blocks in ascending `position` order, applies `font_family`
- [x] 3.2 [GREEN] `notes_controller#show`; `app/views/notes/show.html.erb`
- [x] 3.3 [GREEN] `app/views/blocks/{paragraph,heading,checklist,bulleted_list,table}/_show.html.erb` (static render per type per spec table)
- [x] 3.4 [RED+GREEN] `spec/system/note_editor_spec.rb` — position order across all 5 types; title renders as large text at top

## Phase 4 — WU4 block CRUD (spec: note-editor, remainder) — DONE (PR4: sdd/notes-core-04-block-crud)

- [x] 4.1 [RED] `spec/requests/blocks_spec.rb` — `POST /notes/:id/blocks` appends block at `position = max+1` (all 5 types), turbo_stream append
- [x] 4.2 [GREEN] `app/controllers/blocks_controller.rb#create`; `app/javascript/controllers/popover_controller.js` (type picker); `app/views/notes/_add_block.html.erb`
- [x] 4.3 [RED] `spec/requests/blocks_spec.rb` — `GET /blocks/:id/edit` loads form partial in frame; `PATCH /blocks/:id` saves + swaps to static, 422 re-renders form w/ inline error
- [x] 4.4 [GREEN] `blocks_controller#edit/#update`; `app/views/blocks/{type}/_form.html.erb` (x5: textarea/input, checklist item rows, table grid cells)
- [x] 4.5 [GREEN] `app/javascript/controllers/autosave_controller.js` — debounced blur `requestSubmit()`; no-op/blank blur causes no save
- [x] 4.6 [RED+GREEN] `spec/system/block_editor_spec.rb` — click-to-edit + autosave-on-blur all 5 types; checklist checkbox toggles without opening full form
- [x] 4.7 [RED+GREEN] `spec/requests/blocks_spec.rb` — 404 on another user's note/block (authz)

## Phase 5 — WU5 folder/note CRUD (spec: notes-crud) — DONE (PR5: sdd/notes-core-05-folder-note-crud)

- [x] 5.1 [RED] `spec/requests/folders_spec.rb` — `POST /folders` creates (typed name; blank → "Sin título"), turbo_stream append
- [x] 5.2 [GREEN] `app/controllers/folders_controller.rb#create`; `app/javascript/controllers/inline_edit_controller.js`; `app/views/folders/_inline_form.html.erb`
- [x] 5.3 [RED] `spec/requests/notes_spec.rb` — `POST /folders/:id/notes` creates blank "Sin título" note, turbo_stream updates `#main-panel` with editor (no full nav)
- [x] 5.4 [GREEN] `notes_controller#create`
- [x] 5.5 [RED] `spec/requests/{folders,notes}_spec.rb` — context-menu "Renombrar" PATCH updates name via inline input pattern
- [x] 5.6 [GREEN] `folders_controller#update`, `notes_controller#update`; `app/views/shared/_context_menu.html.erb` (reuses `popover`)
- [x] 5.7 [RED] `spec/requests/{folders,notes}_spec.rb` — `GET confirm_delete` renders correct copy (plain for note/empty folder; cascade+N for non-empty folder); `DELETE` cascades folder→notes→blocks
- [x] 5.8 [GREEN] `folders_controller#confirm_delete/#destroy`, `notes_controller#confirm_delete/#destroy`; `app/javascript/controllers/dialog_controller.js`; `app/views/delete_confirmations/_dialog.html.erb`
- [x] 5.9 [RED+GREEN] `spec/system/notes_crud_spec.rb` — inline create/rename; delete cascade copy; cancel leaves data untouched
- [x] 5.10 [REFACTOR] confirm `inline_edit`/`popover` reused from WU4 (not duplicated); full suite green
- [x] 5.11 [RED+GREEN] `spec/system/notes_crud_spec.rb` (or `note_editor_spec.rb`) — note title is directly editable inline (spec: note-editor "Note title is directly editable inline"): click title text → swaps to an editable input/textarea, autosave-on-blur (reuse `app/javascript/controllers/autosave_controller.js` per the block-editing click-to-edit pattern, spec: note-editor "Autosave on blur, no explicit save button" / "Unmodified blur does not create a spurious save conflict"); `notes_controller#update` persists the new `title`. RED: request/system spec asserting click→editable-field→blur→persisted-and-swapped-back; GREEN: `notes_controller#update` action + `notes/_title.html.erb` (show/edit) partials wired to it.

Note: PR5's final diff is 1,317 changed lines (`git diff --shortstat` PR4-tip `637eb3f`..PR5-tip, excluding `.atl/`/`.codegraph/` housekeeping — 1,266 insertions + 51 deletions), roughly 2.6-3.3x over its ~400-500 line forecast — in the same territory as PR4's 1.8-2x overrun (see PR4 apply-progress "Review Workload Flag"). Drivers: this is genuinely the largest WU (11 tasks vs. 7-9 for prior phases), touches both Folder and Note controllers/views symmetrically (every behavior implemented twice, once per record type), and required a real system spec (`spec/system/notes_crud_spec.rb`, 205 lines) exercising 6 distinct browser/JS interaction flows (inline create, inline rename x2, delete-copy x3, confirm/cancel, title inline-edit) plus 2 new Stimulus controllers, a new shared context-menu partial, a native-`<dialog>` delete confirmation, and CSS for all of it. Consistent with notes-core's established pattern (PR4 also ran well over forecast): the original PR-size forecast in this tasks.md consistently underestimates Hotwire/Stimulus UI work relative to pure backend/model work.
