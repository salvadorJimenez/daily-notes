# Notes Data Model Specification

## Purpose

Defines the persisted Folder → Note → Block domain: schema, associations,
enums, and user-scoping guarantees that every other notes-core capability
builds on.

Continuous-editor (odd/tasks/continuous-editor.md): a note's real content is
now its `body` jsonb — ONE Tiptap/ProseMirror document validated by
`Notes::Document`. The legacy `blocks` table and its rows STAY (with their
Positionable ordering) until the irreversible content discard step (T7e/S8)
runs; they are not rendered or editable anywhere.

## Requirements

### Requirement: Folder ownership and note collection

A Folder MUST belong to exactly one User and MUST have many Notes. Deleting
a Folder MUST cascade-delete all its Notes (and, transitively, their
Blocks). A Folder MUST require a non-blank `name`.

#### Scenario: Folder without a name is invalid

- GIVEN a new Folder with `name` blank
- WHEN it is validated
- THEN validation fails on `name` presence

#### Scenario: Deleting a folder deletes its notes

- GIVEN a Folder with 2 Notes
- WHEN the Folder is destroyed
- THEN both Notes are destroyed
- AND all Blocks belonging to those Notes are destroyed

### Requirement: Note belongs to a folder, owns blocks, and carries its own document

A Note MUST belong to exactly one Folder and MUST have many Blocks.
Deleting a Note MUST cascade-delete its Blocks. A Note MUST require a
non-blank `title`. A Note MUST also carry a `body` jsonb document (default
`{"type":"doc","content":[]}`), validated on every change by
`Notes::Document` — an invalid document makes the whole Note invalid, so a
rejected save answers 422 and nothing invalid reaches the database.

#### Scenario: Note without a title is invalid

- GIVEN a new Note with `title` blank
- WHEN it is validated
- THEN validation fails on `title` presence

#### Scenario: Deleting a note deletes its blocks

- GIVEN a Note with 3 Blocks
- WHEN the Note is destroyed
- THEN all 3 Blocks are destroyed

### Requirement: Note font_family enum

A Note MUST have a `font_family` enum restricted to `sans`, `serif`, `mono`,
defaulting to `sans` when not explicitly set.

#### Scenario: New note defaults to sans

- GIVEN a Note created without specifying `font_family`
- WHEN it is persisted
- THEN `font_family` reads as `sans`

#### Scenario: Invalid font_family value is rejected

- GIVEN a Note assigned `font_family = "italic"`
- WHEN it is validated
- THEN the assignment is rejected (not one of the allowed enum values)

### Requirement: Block belongs to a note with a typed enum (legacy, kept for the discard step)

A Block MUST belong to exactly one Note and MUST have a `block_type` enum
restricted to `paragraph`, `heading`, `checklist`, `bulleted_list`, `table`.
The field is named `block_type`, not `type` — Rails reserves `type` for
Single Table Inheritance, and `Block` is not an STI hierarchy. Blocks are a
LEGACY surface since the continuous editor: nothing renders, edits or
creates them anymore, and their content is discarded (never the notes or
folders) by an explicit, owner-confirmed discard step (T7e/S8) after a
database backup.

#### Scenario: Block requires a valid block_type

- GIVEN a new Block with `block_type = "quote"`
- WHEN it is validated
- THEN the assignment is rejected (not one of the allowed enum values)

### Requirement: Block content shape by type

A Block's `content` MUST be stored as JSONB. For `block_type = table`,
`content` MUST conform to `{ "columns" => [String, ...], "rows" => [[String,
...], ...] }` — every row's length MUST match the `columns` length, and
every cell MUST be plain text. For all other types, `content` MUST hold
plain text (`{ "text" => "..." }`), or, for `checklist`/`bulleted_list`, a
plain-text array of items.

#### Scenario: Table block content matches fixed shape

- GIVEN a Block with `block_type = table` and `content = { "columns" => ["A", "B"], "rows" => [["a1", "b1"]] }`
- WHEN it is validated
- THEN validation passes because every row's length matches `columns` and every cell is a String

#### Scenario: Table block content missing columns/rows is invalid

- GIVEN a Block with `block_type = table` and `content = {}` (no `columns`/`rows`)
- WHEN it is validated
- THEN validation fails on `content` shape

### Requirement: Block position ordering and uniqueness

A Block MUST have an integer `position` that is unique within its parent
Note's scope, establishing render order. Blocks MUST be creatable by
appending (new block position = current max position + 1). Blocks MAY also
be reordered after creation via `Positionable#reposition_scope!`, which
atomically renumbers every Block in the Note to a caller-supplied order
(see `reorder-persistence` and `block-reorder` capabilities for the
persistence contract and drag-and-drop surface).
(Previously: "Blocks MUST be creatable only by appending (new block
position = current max position + 1); no reordering mechanism is in scope
for this change.")

#### Scenario: Two blocks in the same note cannot share a position

- GIVEN a Note with a Block at `position = 0`
- WHEN a second Block is saved with `position = 0` in the same Note
- THEN validation fails on `position` uniqueness within the note

#### Scenario: New block appends at the end

- GIVEN a Note with Blocks at positions 0 and 1
- WHEN a new Block is created for that Note without an explicit position
- THEN the new Block is assigned `position = 2`

#### Scenario: A reordered note still appends new blocks correctly

- GIVEN a Note whose Blocks have been reordered via
  `reposition_scope!` at least once
- WHEN a new Block is created for that Note without an explicit position
- THEN the new Block is assigned `position = current max position + 1`
  with no gaps, exactly as before any reorder occurred

### Requirement: User-scoped data access

All Folder, Note, and Block records MUST be reachable only through their
owning User (Folder.user_id, transitively Note and Block). The system MUST
NOT allow one User to read, update, or delete another User's Folder, Note,
or Block records.

#### Scenario: User cannot access another user's folder

- GIVEN User A owns Folder F
- WHEN User B requests Folder F (show/update/destroy)
- THEN the system responds as if F does not exist for User B (404/not found), not with F's data
