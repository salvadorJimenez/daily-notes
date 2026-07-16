# Delta for Notes Data Model

## MODIFIED Requirements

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
