# Note Editor Specification

## Purpose

Defines how a Note's Blocks are rendered, created, edited, and autosaved in
the main panel, and how the Note's own title is edited.

## Requirements

### Requirement: Blocks render in position order

The Note Editor MUST render a Note's Blocks in ascending `position` order,
top to bottom.

#### Scenario: Blocks render in stored position order

- GIVEN a Note with Blocks at positions 0 (paragraph), 1 (heading), 2 (checklist)
- WHEN the Note Editor renders
- THEN the blocks appear in that same order, top to bottom

### Requirement: Add-block affordance with type picker

The Note Editor MUST show a "+ Agregar bloque" affordance below the last
block. Activating it MUST present a picker for the 5 supported types
(paragraph, heading, checklist, bulleted_list, table).

#### Scenario: Type picker lists all 5 block types

- GIVEN the user clicks "+ Agregar bloque"
- WHEN the type picker opens
- THEN paragraph, heading, checklist, bulleted_list, and table are all offered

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

### Requirement: Static render vs. click-to-edit form per block type

Each Block MUST show a static (read-only) render by default. Clicking a
Block MUST swap it to an editable form matching its type:

| Type | Static render | Edit form |
|---|---|---|
| paragraph / heading | plain / bold-large text | textarea / text input |
| checklist | list of items, each with a toggleable checkbox | per-item text inputs + checkbox toggles |
| bulleted_list | list of bulleted items | per-item text inputs |
| table | fixed grid of plain-text cells | per-cell text inputs, same rows/columns |

#### Scenario: Clicking a paragraph block opens its edit form

- GIVEN a paragraph Block in static render
- WHEN the user clicks it
- THEN it swaps to an editable textarea containing its current text

#### Scenario: Checklist item checkbox is toggleable in static render

- GIVEN a checklist Block in static render with an unchecked item
- WHEN the user clicks that item's checkbox
- THEN the item becomes checked (strikethrough/muted) without opening the full edit form

#### Scenario: Table block edit form preserves the grid shape

- GIVEN a table Block with 2 rows × 3 columns in static render
- WHEN the user clicks it to edit
- THEN the edit form shows the same 2×3 grid with editable text cells

### Requirement: Autosave on blur, no explicit save button

Editing a Block's form MUST persist the change automatically when the
field loses focus (blur). No explicit "Save" control MUST be required.

#### Scenario: Edited text persists on blur

- GIVEN a paragraph Block's edit form is open with edited text
- WHEN the field loses focus
- THEN the Block's content is saved and it swaps back to static render showing the new text

#### Scenario: Unmodified blur does not create a spurious save conflict

- GIVEN a Block's edit form is open with no changes made
- WHEN the field loses focus
- THEN the Block's content remains unchanged and no error occurs

### Requirement: Note title is directly editable inline

The Note's title MUST render as large text at the top of the editor and
MUST be directly editable in place — no separate title screen or modal.

#### Scenario: Editing the title inline updates the note name

- GIVEN a Note titled "Sin título"
- WHEN the user clicks the title text and types "Plan de proyecto", then blurs
- THEN the Note's `name` is saved as "Plan de proyecto"
