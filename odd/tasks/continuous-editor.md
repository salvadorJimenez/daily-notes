# Continuous document editor (Confluence-like)
Branch `continuous-editor` (off main at 60e24f8). Replace the reorderable block sections of a note with ONE continuous rich-text document, limited on purpose so the MVP stays solid and usable. Supersedes T8/S8 of `odd/tasks/notes-sidebar-improvements.md` (L41).
Verify with: `bundle exec rubocop`, `bin/rspec` (including system specs), `bin/brakeman`, `bin/bundler-audit`, `bin/importmap audit`.

## Specs
- S1: "un editor tipo confluence (antes habia dicho word) pero con capacidades limitadas para mantener un mvp solido y usable."
- S2: "Tipo me gustaria que pudiera configurar el titulo de el arvhivo de la manera en la que ya esta. (pero que no se vea como si fuera un input)."
- S3: "Los textos poder cambiarlos te tamaño, headers, negritas. cosas basicas como de word o confluence." Owner decision on size: headings H1-H3 plus normal text only (no free font sizes).
- S4: "Bullet points, checkbox, emojis estaria genial, notas de colores para remarcar statuses, tablas." Owner decision on colored notes: block callouts (full-width colored panel with an emoji: info, success, warning, error); no inline status lozenge in this change.
- S5: "mucho de ese trabajo ya lo tienes pero al final no quiero que esten en secciones reordenables. quiero que este en mi el si quiero mover una parte simplemente corto esa parte y la inserto manualmente en otro lado de el doc." The note is one continuous document with no draggable or reorderable sections; moving content is done by cut and paste inside the document.
- S6: "estaria genial tener commands basicos como en confluence como los que salen apretando / y luego el comando."
- S7: Engine (owner decision): Tiptap/ProseMirror, vendored through importmap (no build step). The document is stored as JSON.
- S8: Existing notes (owner decision, option "Se descartan"): the old block notes are discarded. This is irreversible, so it is the LAST step (T5): a database backup first, then an explicit re-confirmation from the owner before anything is deleted. Until then old and new coexist and nothing is removed.

## Tasks
- [ ] T1 (S7, S8) foundations: vendor Tiptap through importmap, additive `notes.body` jsonb column (no deletion), mount the editor for notes — HIGH RISK item 1 (data/migration): own commit, independent verify, native review — route inline — commit: pending
- [ ] T2 (S1, S2, S3) text editor: autosave, title without input look, bold/italic, headings H1-H3 — route inline — commit: pending
- [ ] T3 (S4) bullet lists, checklists, tables — route inline — commit: pending
- [ ] T4 (S4) colored callouts and emojis — route inline — commit: pending
- [ ] T5 (S6, S5, S8) slash menu, search over document text only (not node names), remove block drag/reorder from the note, rewrite seeds, update specs/openspec/docs/screenshots; then, after backup and the owner's confirmation, discard the old block notes — route inline — commit: pending

## Log
- L1 (user, verbatim): "Ahora si continuemos con T8, es un cambio algo grande asi que vamos a trabajarlo con cuidado. Lo que quiero es un editor tipo confluence (antes habia dicho word) pero con capacidades limitadas para mantener un mvp solido y usable. Tipo me gustaria que pudiera configurar el titulo de el arvhivo de la manera en la que ya esta. (pero que no se vea como si fuera un input). Los textos poder cambiarlos te tamaño, headers, negritas.  cosas basicas como de word o confluence. Bullet points, checkbox, emojis estaria genial, notas de colores para remarcar statuses, tablas. mucho de ese trabajo ya lo tienes pero al final no quiero que esten en secciones reordenables. quiero que este en mi el si quiero mover una parte simplemente corto esa parte y la inserto manualmente en otro lado de el doc. estaria genial tener commands basicos como en confluence como los que salen apretando / y luego el comando. ayudame a definir y refinar esta tarea."
- L2: Exploration map (read-only): there is no editor library today; content is escaped text in 5 typed blocks (`blocks.content` jsonb, drag via SortableJS per row, `blocks_controller`, 5 block types). Search (`Note.matching`, `app/models/note.rb`) matches ANY nested string of the JSON, so a document format would also match node names like "paragraph": T5 must restrict it to text nodes. No sanitizer exists and user content is never `html_safe`; the editor must keep rendering JSON, not raw HTML. Block create/update/reorder specs, seeds, README screenshots, `docs/design-brief.md` and `openspec/specs/note-editor` describe the block model and need updating. SortableJS stays for board columns and tasks.
- L3 (owner decisions, answers to the questionnaire): engine = "Tiptap/ProseMirror (Recomendado)"; size = "Solo headings H1-H3 + normal (Recomendado)"; colored notes = "Callouts de bloque (Recomendado)"; existing notes = "Se descartan" (agent safeguard added in S8: last step, backup, re-confirmation).
