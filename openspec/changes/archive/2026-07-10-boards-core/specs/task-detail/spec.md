# Task Detail Specification

## Purpose

Defines the Task Detail modal: viewing/editing a Task's name,
description, and column assignment (the non-drag move mechanism), and
deleting a Task from within the modal.

## Requirements

### Requirement: Task Detail modal opens pre-filled

Clicking a Task card MUST open the Task Detail modal pre-filled with
that Task's current `name`, `description`, and `column_id` (reflected as
the Column select's selected option).

#### Scenario: Opening a task shows its current values

- GIVEN a Task "Revisar PR" with description "Ver comentarios" in Column
  "To Do"
- WHEN the user clicks the Task's card
- THEN the modal opens showing Name "Revisar PR", Description "Ver
  comentarios", and Column select on "To Do"

### Requirement: Column field lists the board's own columns

The Column field MUST be a `<select>` listing only the Columns
belonging to the Task's own Board, in `position` order, with the Task's
current Column pre-selected.

#### Scenario: Column select only offers the task's board columns

- GIVEN Board X has Columns "To Do", "In Progress", "Done"
- WHEN a Task on Board X opens the Task Detail modal
- THEN the Column select offers exactly those 3 options, none from any
  other Board

### Requirement: Changing and saving the Column field moves the task

Selecting a different Column and saving the form MUST update the Task's
`column_id` to the newly selected Column — this is the sole task-move
mechanism (no drag-and-drop in this change).

#### Scenario: Saving a changed column moves the task

- GIVEN a Task currently in Column "To Do"
- WHEN the user selects "In Progress" in the Column field and clicks
  "Guardar"
- THEN the Task's `column_id` is updated to "In Progress"
- AND the Task now renders in the "In Progress" column on the Board View

#### Scenario: Saving without changing the column leaves it unchanged

- GIVEN a Task currently in Column "To Do"
- WHEN the user edits only the Description field and clicks "Guardar"
- THEN the Task's `column_id` remains "To Do"

### Requirement: Persistent delete link in the modal footer

The Task Detail modal's footer MUST include a persistent "Eliminar
tarea" destructive link, distinct from "Guardar"/"Cancelar", allowing
deletion without leaving the modal flow.

#### Scenario: Deleting a task from the modal footer

- GIVEN the Task Detail modal is open for a Task
- WHEN the user clicks "Eliminar tarea" and confirms the resulting
  Delete Confirmation Dialog
- THEN the Task is destroyed and the modal closes
- AND the Task no longer renders on the Board View
