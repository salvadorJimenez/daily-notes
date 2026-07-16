# Boards Data Model Specification

## Purpose

Defines the persisted Board → Column → Task domain: schema, associations,
position ordering, and user-scoping guarantees that every other
boards-core capability builds on.

## Requirements

### Requirement: Board ownership and column collection

A Board MUST belong to exactly one User and MUST have many Columns.
Deleting a Board MUST cascade-delete all its Columns (and, transitively,
their Tasks). A Board MUST require a non-blank `name`.

#### Scenario: Board without a name is invalid

- GIVEN a new Board with `name` blank
- WHEN it is validated
- THEN validation fails on `name` presence

#### Scenario: Deleting a board deletes its columns and tasks

- GIVEN a Board with 2 Columns, each containing Tasks
- WHEN the Board is destroyed
- THEN both Columns are destroyed
- AND all Tasks belonging to those Columns are destroyed

### Requirement: Column belongs to a board and owns tasks

A Column MUST belong to exactly one Board and MUST have many Tasks.
Deleting a Column MUST cascade-delete its Tasks. A Column MUST require a
non-blank `name`.

#### Scenario: Column without a name is invalid

- GIVEN a new Column with `name` blank
- WHEN it is validated
- THEN validation fails on `name` presence

#### Scenario: Deleting a column deletes its tasks

- GIVEN a Column with 3 Tasks
- WHEN the Column is destroyed
- THEN all 3 Tasks are destroyed

### Requirement: Task belongs to a column

A Task MUST belong to exactly one Column and MUST require a non-blank
`name`. A Task's `description` is optional (MAY be blank).

#### Scenario: Task without a name is invalid

- GIVEN a new Task with `name` blank
- WHEN it is validated
- THEN validation fails on `name` presence

#### Scenario: Task with a blank description is valid

- GIVEN a new Task with `name` present and `description` blank
- WHEN it is validated
- THEN validation passes

### Requirement: Task completion is column-based, not a status field

A Task MUST NOT have a `status`/`done` field. Whether a Task is "complete"
MUST be derived purely from which Column it currently belongs to — a
user-defined convention (e.g. a "Done" column), not a schema-enforced
boolean or enum.

#### Scenario: Task schema has no completion field

- GIVEN a Task record
- WHEN its attributes are inspected
- THEN no `status`, `done`, or `completed` attribute exists on the model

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

### Requirement: Denormalized board and user scoping on Task

A Task MUST carry a denormalized `board_id` and `user_id` (mirroring the
Note/Block pattern), kept in sync with its Column's Board and owning
User, so authorization checks can scope directly without traversing the
Column association.

#### Scenario: Task inherits board_id and user_id from its column

- GIVEN a Column belonging to Board B (owned by User U)
- WHEN a Task is created on that Column
- THEN the Task's `board_id` equals B's id and `user_id` equals U's id

### Requirement: User-scoped data access

All Board, Column, and Task records MUST be reachable only through their
owning User (Board.user_id, transitively Column and Task). The system
MUST NOT allow one User to read, update, or delete another User's Board,
Column, or Task records.

#### Scenario: User cannot access another user's board

- GIVEN User A owns Board B
- WHEN User B (a different user) requests Board B (show/update/destroy)
- THEN the system responds as if B does not exist for that user
  (404/not found), not with B's data
