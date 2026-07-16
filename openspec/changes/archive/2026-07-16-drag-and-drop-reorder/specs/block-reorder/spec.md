# Block Reorder Specification

## Purpose

Defines drag-and-drop reordering of Blocks within a Note — replacing
notes-data-model's append-only position constraint for Blocks with a
user-initiated move to any position, applied uniformly across all 5 block
types.

## Requirements

### Requirement: Blocks are drag-reorderable within their note

The Note Editor MUST let the user drag a Block to a new position within its
own Note's Block list. This MUST work identically for all 5 `block_type`
values (paragraph, heading, checklist, bulleted_list, table) — no type MUST
be excluded from drag reordering.

#### Scenario: Dragging a paragraph block to a new position

- GIVEN a Note with Blocks "A" (paragraph, position 0), "B" (heading,
  position 1), "C" (checklist, position 2)
- WHEN the user drags "A" to after "C"
- THEN "A" ends at position 2, and "B"/"C" shift to positions 0/1

#### Scenario: Table blocks are drag-reorderable like any other type

- GIVEN a Note with a `table` Block at position 1 among 3 Blocks
- WHEN the user drags the table Block to position 0
- THEN the table Block moves to position 0 and the previous position-0 Block
  shifts to position 1

### Requirement: Reorder shifts sibling positions contiguously

Moving a Block to a new position N within its Note MUST shift every sibling
Block between its old and new position by exactly one, so that after the
move all Blocks in the Note occupy a contiguous `0..count-1` sequence with no
gaps or duplicates.

#### Scenario: Moving a block down shifts intervening blocks up

- GIVEN a Note with Blocks at positions 0, 1, 2, 3
- WHEN the Block at position 0 is moved to position 3
- THEN the Blocks previously at positions 1, 2, 3 are now at positions 0, 1, 2

#### Scenario: Moving a block up shifts intervening blocks down

- GIVEN a Note with Blocks at positions 0, 1, 2, 3
- WHEN the Block at position 3 is moved to position 0
- THEN the Blocks previously at positions 0, 1, 2 are now at positions 1, 2, 3

### Requirement: Block reorder is scoped to its own note

A Block MUST only be reorderable among its own Note's siblings. Cross-note
block move MUST NOT be offered as a drag target and MUST be rejected if
attempted via a crafted request.

#### Scenario: Cross-note reorder request is rejected

- GIVEN Block B belongs to Note N1
- WHEN a reorder request targets B with a destination scoped to a different
  Note N2
- THEN the request is rejected and B's `note_id` and `position` remain
  unchanged

### Requirement: Block drag reorder is desktop pointer-only for this change

Block drag reordering MUST be exercised and guaranteed via desktop mouse/
pointer drag interactions. Touch/mobile drag gestures are NOT a tested or
guaranteed behavior of this change.

#### Scenario: Desktop mouse drag reorders a block

- GIVEN a Note Editor open in a desktop browser
- WHEN the user performs a mouse-based drag of a Block to a new position
- THEN the Block's new position persists

### Requirement: No keyboard reorder alternative for blocks

Blocks MUST NOT have a keyboard-operable reorder alternative in this change.
Drag is the only mechanism to reorder Blocks; this is a known accessibility
gap deferred to a follow-up.

#### Scenario: No keyboard path exists to reorder a block

- GIVEN a user operating the Note Editor via keyboard only
- WHEN they attempt to reorder a Block
- THEN no keyboard-accessible control for reordering Blocks is present
