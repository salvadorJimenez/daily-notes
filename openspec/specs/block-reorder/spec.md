# Block Reorder Specification

## Purpose

Defined drag-and-drop reordering of Blocks within a Note. REMOVED by the
continuous editor (odd/tasks/continuous-editor.md, T7b/S5): a note is now
ONE continuous document with NO draggable or reorderable sections — moving
content is done by cut and paste inside the document. This capability is
retired; the spec below records what changed and what deliberately stayed.

## Requirements

### Requirement: Notes have no reorderable sections anymore

The Note Editor MUST NOT offer any mechanism to drag or reorder parts of a
note. The old block routes (`POST /notes/:id/blocks`,
`PATCH /notes/:note_id/blocks/reorder`, `GET /blocks/:id/edit`,
`PATCH /blocks/:id`), the BlocksController and the block row/add-block
partials were removed.

#### Scenario: The block reorder endpoint no longer exists

- GIVEN a note with legacy Block rows in the database
- WHEN a client sends `PATCH /notes/:note_id/blocks/reorder`
- THEN the request does not match any route (404/ RoutingError)

### Requirement: Legacy block data stays untouched until the discard step

The `blocks` table, its rows, the Block model and `Note has_many :blocks`
MUST stay until the irreversible content discard (continuous-editor T7e/S8:
database backup first, then explicit owner re-confirmation) runs. They are
no longer reachable through any UI or route.

#### Scenario: Blocks survive a note page visit

- GIVEN a note with Block rows
- WHEN the note page renders
- THEN the blocks are still in the database and nothing was deleted

### Requirement: SortableJS remains for boards, columns and tasks

The shared `sortable_controller.js` and the `.block-row__handle` /
`.sortable-error` class contract stay for column reorder and task
reorder/move on boards — the note's removal does not touch them.

#### Scenario: Column drag reorder still works

- GIVEN a board with columns
- WHEN the user drags a column to another position
- THEN the new order persists (see `reorder-persistence`)
