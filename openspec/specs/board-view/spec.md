# Board View Specification

## Purpose

Defines how a Board's Columns and Task cards render in the Kanban main
panel, and the append-only creation affordances for new columns and
cards.

## Requirements

### Requirement: Columns render left-to-right in position order

The Board View MUST render a Board's Columns horizontally, left to right,
in ascending `position` order. The number of columns is unlimited and
user-defined. `position` order is no longer purely a function of creation
order: a Column MAY also be moved to a new position via drag-and-drop (see
`column-reorder` capability), and the Board View MUST reflect that new
order on render.
(Previously: the Board View's Purpose framed Column and Task card ordering
as following only "append-only creation affordances," with `position`
order changing exclusively via creating new items — reordering existing
Columns was not in scope.)

#### Scenario: Columns render in stored position order

- GIVEN a Board with Columns "To Do" (0), "In Progress" (1), "Done" (2)
- WHEN the Board View renders
- THEN the columns appear left to right in that order

### Requirement: Column header shows name, task count, and overflow menu

Each Column MUST render a header with its `name`, a badge showing its
current Task count, and a `more-horizontal` overflow icon opening the
rename/delete Context Menu.

#### Scenario: Column header reflects its task count

- GIVEN a Column "To Do" with 3 Tasks
- WHEN the Board View renders
- THEN "To Do"'s header shows a badge reading "3"

### Requirement: Task cards render in position order within their column

Each Column MUST render its Tasks as a vertical stack, top to bottom, in
ascending `position` order. `position` order is no longer purely a
function of creation order: a Task card MAY also be moved to a new
position within its Column, or dragged to a different Column of the same
Board, via drag-and-drop (see `task-reorder` capability), and the Board
View MUST reflect that new order/column on render.
(Previously: the Board View's Purpose framed Column and Task card ordering
as following only "append-only creation affordances," with `position`
order changing exclusively via creating new items — reordering or moving
existing Task cards was not in scope.)

#### Scenario: Task cards render in stored position order

- GIVEN a Column with Tasks "Card A" (0), "Card B" (1)
- WHEN the Board View renders
- THEN "Card A" appears above "Card B" in that Column

### Requirement: Add-column affordance appends a new column

The Board View MUST show a "+ Agregar columna" affordance at the end of
the column row. Activating it MUST append a new Column to the Board
(`position` = current max + 1).

#### Scenario: Adding a column appends it after existing columns

- GIVEN a Board with 2 Columns (positions 0, 1)
- WHEN the user activates "+ Agregar columna"
- THEN a new Column is created with `position = 2`, rendered last

### Requirement: New board seeds three starter columns

Creating a new Board MUST seed it with 3 starter Columns named "To Do",
"In Progress", "Done" (positions 0, 1, 2). This is a convenience
default, not an enforced minimum — the user MAY delete all seeded
columns down to zero.

#### Scenario: New board starts with 3 seeded columns

- GIVEN the user creates a new Board
- WHEN the Board is persisted
- THEN it has exactly 3 Columns named "To Do", "In Progress", "Done" in
  that order

#### Scenario: A board can be emptied of all columns

- GIVEN a Board with only its 3 seeded Columns, all empty of Tasks
- WHEN the user deletes all 3 Columns
- THEN the Board persists with 0 Columns and no error occurs

### Requirement: Inline quick-add for task cards per column

Each Column MUST show a "+ Agregar tarjeta" affordance that expands into
an inline single-line name input. Confirming it MUST create a Task with
that `name`, a blank `description`, appended to that Column (`position`
= current max + 1) — no modal.

#### Scenario: Quick-add creates a name-only task

- GIVEN the user activates "+ Agregar tarjeta" on Column "To Do" (2
  existing Tasks)
- WHEN they type "Revisar PR" and confirm
- THEN a Task "Revisar PR" with blank `description` is created at
  `position = 2` in "To Do"
