# Delta for Board View

## MODIFIED Requirements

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
