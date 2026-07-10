# Boards CRUD Specification

## Purpose

Defines the inline create, rename, and contents-aware delete flows for
Boards, Columns, and Tasks, including cascade-delete correctness and
cross-board task-move validation.

## Requirements

### Requirement: Inline board creation

A "+" affordance next to the "TABLEROS" label MUST insert a new Board
row in-place with an active inline text input (placeholder "Nuevo
tablero"). Pressing Enter MUST confirm the name; an empty name MUST
fall back to "Tablero sin título". The created Board MUST be seeded
with 3 starter Columns. No modal MUST be used.

#### Scenario: Creating a board with a typed name

- GIVEN the user clicks "+" next to "TABLEROS"
- WHEN they type "Sprint 12" and press Enter
- THEN a new Board named "Sprint 12" appears, seeded with To Do / In
  Progress / Done

#### Scenario: Creating a board with an empty name falls back

- GIVEN the user clicks "+" next to "TABLEROS"
- WHEN they press Enter without typing anything
- THEN a new Board named "Tablero sin título" is created

### Requirement: Inline column creation

A "+ Agregar columna" affordance at the end of the Board View's column
row MUST insert a new Column with an active inline text input. Pressing
Enter MUST confirm the name; an empty name MUST fall back to "Sin
título".

#### Scenario: Creating a column with a typed name

- GIVEN the user activates "+ Agregar columna" on a Board
- WHEN they type "Review" and press Enter
- THEN a new Column named "Review" appears at the end of the row, empty
  of Tasks

### Requirement: Rename via Context Menu

Board, Column, and Task rows/cards MUST expose a context-menu icon on
hover, opening a popover with "Renombrar" and "Eliminar". Selecting
"Renombrar" MUST turn the item's label into the same inline text input
pattern used at creation.

#### Scenario: Renaming a board via context menu

- GIVEN the user opens the context menu on Board "Sprint 12" and
  selects "Renombrar"
- WHEN they type "Sprint 13" and press Enter
- THEN the Board's name is updated to "Sprint 13"

#### Scenario: Renaming a column via context menu

- GIVEN the user opens the context menu on Column "To Do" and selects
  "Renombrar"
- WHEN they type "Backlog" and press Enter
- THEN the Column's name is updated to "Backlog"

### Requirement: Contents-aware delete confirmation copy

Selecting "Eliminar" MUST open a Delete Confirmation Dialog whose body
copy depends on whether the target has children:

- A Task, or an empty Column (0 tasks), or an empty Board (0 columns),
  MUST show: "Esta acción no se puede deshacer."
- A Column with N ≥ 1 Tasks MUST show: "Esta acción también eliminará
  sus N tareas. No se puede deshacer."
- A Board with N ≥ 1 Tasks (summed across all its Columns) MUST show:
  "Esta acción también eliminará sus N tareas. No se puede deshacer."

#### Scenario: Deleting a task shows plain copy

- GIVEN the user opens the context menu on a Task and selects "Eliminar"
- WHEN the Delete Confirmation Dialog opens
- THEN its body reads "Esta acción no se puede deshacer."

#### Scenario: Deleting a non-empty column shows cascade copy with the count

- GIVEN a Column "To Do" containing 4 Tasks
- WHEN the user selects "Eliminar" on it
- THEN the dialog's body reads "Esta acción también eliminará sus 4
  tareas. No se puede deshacer."

#### Scenario: Deleting a non-empty board shows cascade copy with the total task count

- GIVEN a Board with 2 Columns containing 3 and 2 Tasks respectively
- WHEN the user selects "Eliminar" on the Board
- THEN the dialog's body reads "Esta acción también eliminará sus 5
  tareas. No se puede deshacer."

### Requirement: Confirmed delete cascades correctly

Confirming "Eliminar" MUST delete the target. For a Board, this MUST
cascade-delete all its Columns and each Column's Tasks. For a Column,
this MUST cascade-delete its Tasks.

#### Scenario: Confirming board deletion removes its columns and tasks

- GIVEN a Board "Sprint 12" with 2 Columns, each with Tasks
- WHEN the user confirms "Eliminar" in the dialog
- THEN the Board, its Columns, and all their Tasks are removed
- AND the Board row no longer appears in TABLEROS

#### Scenario: Cancelling the dialog leaves data untouched

- GIVEN the Delete Confirmation Dialog is open for a Task
- WHEN the user clicks "Cancelar"
- THEN the Task is not deleted and the dialog closes

### Requirement: Cross-board task-move validation

A Task's `column_id` MUST only ever be assignable to a Column belonging
to that Task's own Board. A request attempting to reassign a Task to a
Column of a different Board MUST be rejected.

#### Scenario: Assigning a task to another board's column is rejected

- GIVEN Task T belongs to Board X, and Column C belongs to Board Y (a
  different board)
- WHEN a request attempts to set T's `column_id` to C
- THEN the update is rejected and T's `column_id` is unchanged
