# Delta for App Shell

## MODIFIED Requirements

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
