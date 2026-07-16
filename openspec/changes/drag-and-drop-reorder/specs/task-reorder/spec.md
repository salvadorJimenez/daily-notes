# Task Reorder Specification

## Purpose

Defines drag-and-drop reordering of Task cards within a Column, and
drag-based moving of a Task across Columns of the same Board — a second,
drag-based path that coexists with the already-shipped Task Detail modal
Column-select move (task-detail spec).

## Requirements

### Requirement: Tasks are drag-reorderable within their column

The Board View MUST let the user drag a Task card to a new position within
its own Column's Task stack.

#### Scenario: Dragging a task within its column

- GIVEN a Column with Tasks "A" (0), "B" (1), "C" (2)
- WHEN the user drags "C" to before "A"
- THEN "C" ends at position 0, and "A"/"B" shift to positions 1/2

### Requirement: Reorder shifts sibling positions contiguously within a column

Moving a Task to a new position N within its Column MUST shift every
sibling Task between its old and new position by exactly one, so that after
the move all Tasks in the Column occupy a contiguous `0..count-1` sequence
with no gaps or duplicates.

#### Scenario: Moving a task down shifts intervening tasks up

- GIVEN a Column with Tasks at positions 0, 1, 2, 3
- WHEN the Task at position 0 is moved to position 3 within the same column
- THEN the Tasks previously at positions 1, 2, 3 are now at positions 0, 1, 2

### Requirement: Tasks are drag-movable across columns of the same board

The Board View MUST let the user drag a Task card from one Column into a
different Column belonging to the same Board. On drop, the Task's
`column_id` MUST update to the destination Column, and BOTH the source and
destination Columns' Task positions MUST end contiguous (`0..count-1`, no
gaps or duplicates) after the move.

#### Scenario: Dragging a task into another column on the same board

- GIVEN Column "To Do" has Task "X" at position 0 and Task "Y" at position 1
- AND Column "In Progress" has Task "Z" at position 0
- WHEN the user drags "X" into "In Progress" at position 0
- THEN "X"'s `column_id` becomes "In Progress" with position 0
- AND "Z" shifts to position 1 in "In Progress"
- AND "Y" keeps its position (1) in "To Do" — the source column is not renumbered, leaving a harmless gap

### Requirement: Cross-board task drag move is rejected identically to the modal guard

A drag-based cross-column Task move MUST be scoped to Columns of the Task's
own Board and MUST be rejected under the same condition as the existing
Task Detail modal Column-select move (task-detail spec, `@task.board.columns`
scoping): a destination Column belonging to a different Board — even one
owned by the same user — MUST be rejected, leaving the Task's `column_id`
and `position` unchanged.

#### Scenario: Drag move to a foreign board's column is rejected

- GIVEN Task T belongs to Board B1
- AND Column C2 belongs to a different Board B2 (owned by the same user)
- WHEN the user attempts to drag T into C2
- THEN the move is rejected and T's `column_id` and `position` remain
  unchanged

### Requirement: Drag move and modal Column-select move produce consistent results

The drag-based cross-column move and the Task Detail modal's Column-select
move (task-detail spec, unchanged by this feature) MUST coexist as two
independent ways to move a Task between Columns of the same Board. Either
mechanism MUST leave the Task and both affected Columns' Tasks in a valid,
contiguously-positioned state, regardless of which mechanism was used or in
which order they are interleaved.

#### Scenario: Task moved via drag is subsequently movable via the modal

- GIVEN a Task moved from "To Do" to "In Progress" via drag
- WHEN the user opens that Task's Task Detail modal and selects "Done" in
  the Column field, then saves
- THEN the Task's `column_id` becomes "Done"
- AND "In Progress" and "Done" Tasks remain contiguously positioned

#### Scenario: Task moved via the modal is subsequently reorderable via drag

- GIVEN a Task moved from "To Do" to "Done" via the Task Detail modal
- WHEN the user drags that Task to a new position within "Done"
- THEN the Task's new position within "Done" persists and "Done" Tasks
  remain contiguously positioned

### Requirement: Task drag reorder/move is desktop pointer-only for this change

Task drag reordering and cross-column drag move MUST be exercised and
guaranteed via desktop mouse/pointer drag interactions. Touch/mobile drag
gestures are NOT a tested or guaranteed behavior of this change. The Task
Detail modal Column-select move remains available as the keyboard-accessible
way to move a Task between columns (task-detail spec, unchanged).

#### Scenario: Desktop mouse drag moves a task across columns

- GIVEN a Board View open in a desktop browser
- WHEN the user performs a mouse-based drag of a Task card into another
  Column of the same Board
- THEN the Task's new `column_id` and position persist
