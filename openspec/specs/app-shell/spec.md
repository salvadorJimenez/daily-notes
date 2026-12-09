# App Shell Specification

## Purpose

Defines the persistent sidebar shell (NOTAS/TABLEROS) and main panel that
hosts the Note Editor and future Board view, including the collapsible
regions' reflow behavior.

## Requirements

### Requirement: NOTAS renders the real Folder→Note tree

The sidebar's NOTAS region MUST render the current user's Folders as a
one-level tree, each Folder expandable to show its own Notes nested beneath
it. Folders MUST render collapsed by default unless the user has expanded
them in the current session.

#### Scenario: NOTAS shows folders with notes nested when expanded

- GIVEN the user has a Folder "Trabajo" containing 2 Notes
- WHEN the sidebar renders and "Trabajo" is expanded
- THEN both Notes render as rows nested under "Trabajo"

#### Scenario: Collapsed folder hides its notes

- GIVEN a Folder "Trabajo" is collapsed
- WHEN the sidebar renders
- THEN "Trabajo" shows only its row (name + chevron), no Note rows beneath it

### Requirement: TABLEROS renders the real Board list

The sidebar's TABLEROS region MUST render the current user's Boards as
a flat list (no nested tree — unlike NOTAS' Folder→Note hierarchy,
Boards have no intermediate grouping level). Each Board row MUST
support the same inline-create/collapse/reflow pattern already built
for Folder rows in notes-core (hover affordances, inline rename,
Context Menu), reusing existing sidebar CSS/JS with no new controllers.
(Previously: rendered a static empty-state placeholder and MUST NOT
attempt to query or render real board data.)

#### Scenario: TABLEROS shows the user's boards instead of a placeholder

- GIVEN the user has 2 Boards, "Sprint 12" and "Personal"
- WHEN the sidebar renders
- THEN the TABLEROS region shows both Board rows and no placeholder

#### Scenario: TABLEROS with no boards shows an empty list, not an error

- GIVEN the user has 0 Boards
- WHEN the sidebar renders
- THEN the TABLEROS region renders an empty list (no board rows) and no
  error

### Requirement: Sections are independently collapsible

Both NOTAS and TABLEROS MUST expose a chevron toggle on their section
header that collapses/expands that section independently of the other.

#### Scenario: Collapsing NOTAS leaves TABLEROS state unchanged

- GIVEN both NOTAS and TABLEROS are expanded
- WHEN the user clicks NOTAS's chevron
- THEN NOTAS collapses to its header row only
- AND TABLEROS's expansion state does not change

### Requirement: Sidebar middle region keeps fixed slots on collapse

The flexible middle region hosting NOTAS and TABLEROS MUST keep each section
in its own fixed slot, so collapsing one section never moves the other,
observable as follows:

- Both expanded → each region occupies an equal (50/50) share of the
  middle region, each scrolling internally if its content overflows.
- One collapsed → the collapsed region shrinks to just its header row,
  pinned to the top of its own slot; the other section keeps its position
  and its 50% slot (it does not grow, and a collapsed TABLEROS does not
  move to the bottom of the sidebar).
- Both collapsed → both regions shrink to header-row height only, each at
  the top of its own slot, and each add button stays level with its own
  header.

(Changed by the user request "La seccion de Notas y Tableros ... quedaran
fijas, ahora mismo cuando minimizo un tablero se va hasta abajo"; it
replaces the earlier "collapsed section frees its space for its sibling"
behavior.)

#### Scenario: Both sections expanded split evenly

- GIVEN NOTAS and TABLEROS are both expanded
- WHEN the sidebar renders
- THEN NOTAS and TABLEROS each occupy half of the middle region's height

#### Scenario: Collapsing one section does not move either header

- GIVEN NOTAS and TABLEROS are both expanded
- WHEN the user collapses NOTAS
- THEN NOTAS shrinks to its header row only
- AND the TABLEROS header stays at the same position as before
- WHEN the user expands NOTAS again and collapses TABLEROS instead
- THEN the NOTAS and TABLEROS headers are both still at their original positions

#### Scenario: Both collapsed shrink to headers only

- GIVEN NOTAS and TABLEROS are both expanded
- WHEN the user collapses both sections
- THEN both regions render as header rows only, with no list content visible

#### Scenario: Overflowing content scrolls within its own region, not the page

- GIVEN NOTAS is expanded and its Folder list exceeds its allotted height
- WHEN the sidebar renders
- THEN NOTAS shows an internal scrollbar for its own content
- AND TABLEROS's position/height is unaffected

### Requirement: Main panel shows an empty state with nothing selected

The main panel MUST show a centered empty-state message when no Note or
Board is currently selected, instead of a blank panel.

#### Scenario: No note or board selected

- GIVEN the user has not selected any Note or Board
- WHEN the app shell renders
- THEN the main panel shows a centered "select a note or board" empty state
