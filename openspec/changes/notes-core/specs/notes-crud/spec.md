# Notes CRUD Specification

## Purpose

Defines the inline create, rename, and contents-aware delete flows for
Folders and Notes in the sidebar, including cascade-delete correctness.

## Requirements

### Requirement: Inline folder creation

A "+" affordance next to the "NOTAS" label MUST insert a new Folder row
in-place with an active inline text input (placeholder "Nueva carpeta").
Pressing Enter MUST confirm the name; an empty name MUST fall back to
"Sin título". No modal MUST be used.

#### Scenario: Creating a folder with a typed name

- GIVEN the user clicks "+" next to "NOTAS"
- WHEN they type "Trabajo" and press Enter
- THEN a new Folder named "Trabajo" appears, collapsed and empty

#### Scenario: Creating a folder with an empty name falls back

- GIVEN the user clicks "+" next to "NOTAS"
- WHEN they press Enter without typing anything
- THEN a new Folder named "Sin título" is created

### Requirement: Inline note creation inside a folder

A "+" icon MUST appear on-hover on a Folder row (leading position, before
the context-menu icon). Clicking it MUST create a blank Note named "Sin
título" inside that Folder and open it directly in the Note Editor — no
inline text input step for note creation.

#### Scenario: Creating a note opens it directly in the editor

- GIVEN the user hovers Folder "Trabajo" and clicks its "+" icon
- WHEN the note is created
- THEN a Note named "Sin título" exists inside "Trabajo"
- AND the Note Editor opens showing that new Note

### Requirement: Rename via Context Menu

Folder and Note rows MUST expose a context-menu icon on hover, opening a
popover with "Renombrar" and "Eliminar". Selecting "Renombrar" MUST turn
the row's label into the same inline text input pattern used at creation.

#### Scenario: Renaming a folder via context menu

- GIVEN the user opens the context menu on Folder "Trabajo" and selects "Renombrar"
- WHEN they type "Proyectos" and press Enter
- THEN the Folder's name is updated to "Proyectos"

#### Scenario: Renaming a note via context menu

- GIVEN the user opens the context menu on Note "Sin título" and selects "Renombrar"
- WHEN they type "Plan Q3" and press Enter
- THEN the Note's name is updated to "Plan Q3"

### Requirement: Contents-aware delete confirmation copy

Selecting "Eliminar" from the context menu MUST open a Delete Confirmation
Dialog whose body copy depends on whether the target has children:

- A Note, or an empty Folder (0 notes), MUST show: "Esta acción no se
  puede deshacer."
- A Folder with N ≥ 1 notes MUST show: "Esta acción también eliminará sus
  N notas. No se puede deshacer." (N reflects the actual note count.)

#### Scenario: Deleting a note shows plain copy

- GIVEN the user opens the context menu on a Note and selects "Eliminar"
- WHEN the Delete Confirmation Dialog opens
- THEN its body reads "Esta acción no se puede deshacer."

#### Scenario: Deleting an empty folder shows plain copy

- GIVEN a Folder with 0 Notes
- WHEN the user selects "Eliminar" on it
- THEN the dialog's body reads "Esta acción no se puede deshacer."

#### Scenario: Deleting a non-empty folder shows cascade copy with the count

- GIVEN a Folder "Trabajo" containing 3 Notes
- WHEN the user selects "Eliminar" on it
- THEN the dialog's body reads "Esta acción también eliminará sus 3 notas. No se puede deshacer."

### Requirement: Confirmed delete cascades correctly

Confirming "Eliminar" in the dialog MUST delete the target. For a Folder,
this MUST cascade-delete all its Notes and each Note's Blocks.

#### Scenario: Confirming folder deletion removes its notes and blocks

- GIVEN a Folder "Trabajo" with 2 Notes, each having Blocks
- WHEN the user confirms "Eliminar" in the dialog
- THEN the Folder, its 2 Notes, and all their Blocks are removed
- AND the Folder row no longer appears in NOTAS

#### Scenario: Cancelling the dialog leaves data untouched

- GIVEN the Delete Confirmation Dialog is open for a Note
- WHEN the user clicks "Cancelar"
- THEN the Note is not deleted and the dialog closes
