# Column Reorder Specification

## Purpose

Defines drag-and-drop reordering of Columns within a Board — replacing
boards-data-model's append-only position constraint for Columns with a
user-initiated move to any position.

## Requirements

### Requirement: Columns are drag-reorderable within their board

The Board View MUST let the user drag a Column to a new horizontal position
within its own Board's Column row.

#### Scenario: Dragging a column to a new position

- GIVEN a Board with Columns "To Do" (0), "In Progress" (1), "Done" (2)
- WHEN the user drags "Done" to before "To Do"
- THEN "Done" ends at position 0, and "To Do"/"In Progress" shift to
  positions 1/2

### Requirement: Reorder shifts sibling positions contiguously

Moving a Column to a new position N within its Board MUST shift every
sibling Column between its old and new position by exactly one, so that
after the move all Columns on the Board occupy a contiguous `0..count-1`
sequence with no gaps or duplicates.

#### Scenario: Moving a column right shifts intervening columns left

- GIVEN a Board with Columns at positions 0, 1, 2, 3
- WHEN the Column at position 0 is moved to position 3
- THEN the Columns previously at positions 1, 2, 3 are now at positions
  0, 1, 2

#### Scenario: Moving a column left shifts intervening columns right

- GIVEN a Board with Columns at positions 0, 1, 2, 3
- WHEN the Column at position 3 is moved to position 0
- THEN the Columns previously at positions 0, 1, 2 are now at positions
  1, 2, 3

### Requirement: Column reorder is scoped to its own board

A Column MUST only be reorderable among its own Board's siblings.
Cross-board column move MUST NOT be offered as a drag target and MUST be
rejected if attempted via a crafted request.

#### Scenario: Cross-board reorder request is rejected

- GIVEN Column C belongs to Board B1
- WHEN a reorder request targets C with a destination scoped to a different
  Board B2
- THEN the request is rejected and C's `board_id` and `position` remain
  unchanged

### Requirement: Column drag reorder is desktop pointer-only for this change

Column drag reordering MUST be exercised and guaranteed via desktop mouse/
pointer drag interactions. Touch/mobile drag gestures are NOT a tested or
guaranteed behavior of this change.

#### Scenario: Desktop mouse drag reorders a column

- GIVEN a Board View open in a desktop browser
- WHEN the user performs a mouse-based drag of a Column to a new position
- THEN the Column's new position persists

### Requirement: No keyboard reorder alternative for columns

Columns MUST NOT have a keyboard-operable reorder alternative in this
change. Drag is the only mechanism to reorder Columns; this is a known
accessibility gap deferred to a follow-up.

#### Scenario: No keyboard path exists to reorder a column

- GIVEN a user operating the Board View via keyboard only
- WHEN they attempt to reorder a Column
- THEN no keyboard-accessible control for reordering Columns is present
