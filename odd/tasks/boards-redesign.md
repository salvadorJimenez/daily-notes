# Boards redesign (V6, first delivery)
Branch `boards-redesign` off main. Image attachments are the second delivery, not part of this document.

## Specs
- S1: "Ayudame a hacer un improvement sobre toda la seccion de tableros ya que siento que ahora mismo esta muy pobre, funciona como un MVP y el drag and drop no se siente natural."
- S2: cards gain "Fecha límite" (shown on the card, highlighted when overdue).
- S3: cards gain "Etiquetas de color" (to classify cards).
- S4: cards gain "Checklist" (subtasks with progress, e.g. 2/5).
- S5: cards are dragged from "Toda la tarjeta" (a plain click still opens the detail).
- S6: "Maquetas primero": show 2 or 3 visual proposals and the owner picks one before production code.

## Tasks
- [x] B1 (S6) design system sync and 3 board mockups in `design/boards-redesign/` — inline — commit: d8b8df3
- [ ] B2 (S1, S5) drag and drop: whole-card drag, animation, drop placeholder, usable empty columns, touch — commit: pending
- [ ] B3 (S1) visual redesign following the chosen mockup — commit: pending
- [ ] B4 (S2) due date — commit: pending
- [ ] B5 (S3) color labels — commit: pending
- [ ] B6 (S4) checklist with progress — commit: pending

## Log
- L1 (user, verbatim, 2026-12-15, point 6): "6.- Ayudame a hacer un improvement sobre toda la seccion de tableros ya que siento que ahora mismo esta muy pobre, funciona como un MVP y el drag and drop no se siente natural. Quisiera tambien hacer atachments de imagenes. Tambien en las notas entonces de una ves imbestiga como hacer eso."
- L2 (user): approved splitting V6 into two deliveries, boards first and images second ("ok de acuerdo, adelante").
- L3 (owner answers): cards = "Fecha límite, Etiquetas de color, Checklist"; drag = "Toda la tarjeta"; design = "Maquetas primero".
- L4 (exploration): unnatural drag comes from native HTML5 drag (`forceFallback: false`), no animation/placeholder styles, handle-only dragging, empty columns without a drop area, fixed 280px columns. Constraint: `sortable_controller.js` documents a nested-Sortable bug under fallback mode; system specs use `spec/support/native_drag_helper.rb`. Reorder/move endpoints (`ids[]`, `column_id`, `head :ok`) stay.
- L5 (agent): B1 verified in the browser on the three artboards: a simulated drag moves a card between columns and leaves no leftover, a drag does not open the detail, a plain click does. design/boards-redesign/: A 01-carriles, B 02-tarjetas-ricas, C 03-lista-agrupada. Waiting for the owner's choice (S6) before production code.
