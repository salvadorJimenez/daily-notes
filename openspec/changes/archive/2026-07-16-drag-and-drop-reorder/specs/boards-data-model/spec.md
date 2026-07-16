# Delta for Boards Data Model

## MODIFIED Requirements

### Requirement: Column position ordering and uniqueness

A Column MUST have an integer `position` unique within its parent Board's
scope. Columns MUST be creatable by appending (new column position =
current max position + 1). Columns MAY also be reordered after creation via
`Positionable#reposition_scope!`, which atomically renumbers every Column
on the Board to a caller-supplied order (see `reorder-persistence` and
`column-reorder` capabilities for the persistence contract and
drag-and-drop surface).
(Previously: "Columns MUST be creatable only by appending (new column
position = current max position + 1); no reordering mechanism is in scope
for this change.")

#### Scenario: Two columns in the same board cannot share a position

- GIVEN a Board with a Column at `position = 0`
- WHEN a second Column is saved with `position = 0` on the same Board
- THEN validation fails on `position` uniqueness within the board

#### Scenario: New column appends at the end

- GIVEN a Board with Columns at positions 0 and 1
- WHEN a new Column is created for that Board without an explicit position
- THEN the new Column is assigned `position = 2`

#### Scenario: A reordered board still appends new columns correctly

- GIVEN a Board whose Columns have been reordered via
  `reposition_scope!` at least once
- WHEN a new Column is created for that Board without an explicit position
- THEN the new Column is assigned `position = current max position + 1`
  with no gaps, exactly as before any reorder occurred

### Requirement: Task position ordering and uniqueness

A Task MUST have an integer `position` unique within its parent Column's
scope. Tasks MUST be creatable by appending (new task position = current
max position + 1). Tasks MAY also be reordered after creation via
`Positionable#reposition_scope!`, which atomically renumbers every Task in
the Column to a caller-supplied order, or moved to a different Column of
the same Board (see `reorder-persistence` and `task-reorder` capabilities
for the persistence contract and drag-and-drop surface).
(Previously: "Tasks MUST be creatable only by appending (new task position
= current max position + 1); no reordering mechanism is in scope for this
change.")

#### Scenario: Two tasks in the same column cannot share a position

- GIVEN a Column with a Task at `position = 0`
- WHEN a second Task is saved with `position = 0` in the same Column
- THEN validation fails on `position` uniqueness within the column

#### Scenario: New task appends at the end

- GIVEN a Column with Tasks at positions 0 and 1
- WHEN a new Task is created for that Column without an explicit position
- THEN the new Task is assigned `position = 2`

#### Scenario: A reordered column still appends new tasks correctly

- GIVEN a Column whose Tasks have been reordered via
  `reposition_scope!` at least once
- WHEN a new Task is created for that Column without an explicit position
- THEN the new Task is assigned `position = current max position + 1`
  with no gaps, exactly as before any reorder occurred
