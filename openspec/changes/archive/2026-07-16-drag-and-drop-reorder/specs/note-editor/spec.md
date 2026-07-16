# Delta for Note Editor

## MODIFIED Requirements

### Requirement: New blocks append at the end

Creating a block via the type picker MUST append it after the last
existing block. Once created, a block MAY be moved to a different position
within the same Note via drag-and-drop (see `block-reorder` capability);
this does not change how new blocks are created.
(Previously: "Creating a block via the type picker MUST append it after the
last existing block; no reordering mechanism exists in this change.")

#### Scenario: New block gets the next position

- GIVEN a Note with 2 existing Blocks (positions 0, 1)
- WHEN the user creates a new block via the type picker
- THEN the new block is rendered last, with `position = 2`
