# Note Editor Specification

## Purpose

Defines how a Note's ONE continuous rich-text document is edited, stored and
autosaved in the main panel, and how the Note's own title is edited.

Continuous-editor (odd/tasks/continuous-editor.md): the note is no longer a
list of reorderable blocks — it is one Tiptap/ProseMirror document stored as
JSON on `notes.body`. The old per-block UI (drag handles, click-to-edit
frames, the "+ Agregar bloque" picker) was removed in T7b; the `blocks` table
and its rows stay in the database until the explicit discard step (S8) runs.

## Requirements

### Requirement: One continuous document per note

The Note Editor MUST render the note as ONE continuous rich-text document
(Tiptap/ProseMirror), followed by the note's title and folder breadcrumb
above it. The note MUST NOT have draggable or reorderable sections; moving
content MUST be done by cut and paste inside the document.

#### Scenario: The note page shows only the continuous editor

- GIVEN a Note with legacy Block rows still in the database
- WHEN the Note Editor renders
- THEN only the title and the continuous document are shown
- AND no block rows, drag handles or add-block affordance appear

### Requirement: The document is stored as validated JSON

The document MUST be stored as Tiptap/ProseMirror JSON on `notes.body`
(jsonb). Every save MUST be validated by `Notes::Document`'s allowlist
(node types, marks, attributes, parent/child rules, 1 MB cap); a rejected
document MUST answer 422 and leave the stored note unchanged.

#### Scenario: An invalid document is rejected with 422

- GIVEN a client sends a document with a node type outside the allowlist
- WHEN the note is updated
- THEN the response is 422
- AND the stored note (title and body) is unchanged

### Requirement: Autosave without an explicit save button

Editing the document MUST persist it automatically: debounced while typing,
flushed when leaving the note or hiding the page. A failed save MUST show a
visible Spanish status ("No se pudo guardar. Reintentando al seguir
escribiendo.") and a later successful edit clears it.

#### Scenario: Typed text survives a reload

- GIVEN the user types into the document
- WHEN the autosave settles and the page is reloaded
- THEN the document shows the typed text

### Requirement: Note title is directly editable inline

The Note's title MUST render as large text at the top of the editor and MUST
be directly editable in place — no separate title screen or modal, and no
input-look chrome (no underline, border, ring or shadow in any state).

#### Scenario: Editing the title inline updates the note name

- GIVEN a Note titled "Sin título"
- WHEN the user clicks the title text and types "Plan de proyecto", then blurs
- THEN the Note's `title` is saved as "Plan de proyecto"

### Requirement: Basic text formatting through a floating bar

Selecting text MUST show a floating bar over the selection with: bold,
italic, strikethrough, headings H1-H3 and normal text (no free font sizes).
Every action MUST also work through keyboard shortcuts, and the bar must not
apply inside blocks where formatting is not allowed (code blocks, table
cells).

#### Scenario: Making a heading out of a paragraph

- GIVEN the caret is in a paragraph of text
- WHEN the user applies "Título 1"
- THEN the paragraph becomes a level-1 heading keeping its text
- AND the stored document is accepted by the validator

### Requirement: Lists and checklists

The document MUST support flat bullet lists and task checklists (a checkbox
per item, clickable, completion shown with strikethrough). Lists stay flat:
no nested lists, no ordered lists, and an item holds exactly one paragraph.

#### Scenario: Clicking a checklist checkbox persists completion

- GIVEN a checklist item in the document
- WHEN the user clicks its checkbox
- THEN the item is stored with `checked: true` and reads as done

### Requirement: Code blocks via /code and backticks

The slash command `/code` (or typing three backticks, with an optional
language word) MUST insert a code block: monospace, whitespace and
indentation preserved, no formatting inside. Syntax highlighting, language
picker and copy button are out of scope unless the owner asks.

#### Scenario: Typing into a code block stores plain text

- GIVEN a code block in the document
- WHEN the user types text with indentation
- THEN the stored text is verbatim, with no marks

### Requirement: Tables with row and column controls

`/tabla` MUST insert a 3x3 table with a header row. While the caret is in a
table, a floating bar MUST offer add/remove row and column and delete table
(Spanish labels, keyboard-reachable with Mod-Alt-T), Tab and Shift-Tab move
between cells and Tab in the last cell adds a row. A cell holds paragraphs
only, and the document always keeps a paragraph after a table.

#### Scenario: Adding a row from the floating bar

- GIVEN the caret is inside a table cell
- WHEN the user runs "Agregar fila abajo"
- THEN the table gains one empty row below the active one in a single undo
  step
- AND the stored document is accepted by the validator

### Requirement: Callouts and emojis

`/info`, `/exito`, `/advertencia` and `/error` MUST turn the current block
into a colored callout (a full-width panel with an emoji in a gutter: info,
success, warning, error). `/emoji` MUST insert a curated emoji as plain text
at the caret. A callout holds paragraphs only.

#### Scenario: Wrapping a paragraph as a callout

- GIVEN the caret is in a paragraph
- WHEN the user runs `/exito`
- THEN the paragraph becomes a callout with variant "exito" and a default
  emoji, keeping its text

### Requirement: The slash menu offers the block commands

Typing `/` on an empty line (also inside headings, list items and task items)
MUST open a keyboard-driven menu with the block commands in Spanish: Título
1-3, Texto normal, Lista con viñetas, Lista de tareas, Bloque de código,
Tabla and the four callouts, plus `/emoji`. Running a command converts the
current block and keeps the text already typed.

#### Scenario: The menu lists the commands and runs them with Enter

- GIVEN the user types "/" in a paragraph
- WHEN the menu opens
- THEN the block commands are listed with Spanish labels
- AND pressing Enter on a command converts the current block, leaves the
  caret collapsed and keeps typing where it was
