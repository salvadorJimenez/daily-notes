# Boards redesign (V6, first delivery)
Branch `boards-redesign` off main. Image attachments are the second delivery, not part of this document.

## Specs
- S1: "Ayudame a hacer un improvement sobre toda la seccion de tableros ya que siento que ahora mismo esta muy pobre, funciona como un MVP y el drag and drop no se siente natural."
- S2: cards gain "Fecha límite" (shown on the card, highlighted when overdue).
- S3: cards gain "Etiquetas de color" (to classify cards).
- S4: cards gain "Checklist" (subtasks with progress, e.g. 2/5).
- S5: cards are dragged from "Toda la tarjeta" (a plain click still opens the detail).
- S6: "Maquetas primero": show 2 or 3 visual proposals and the owner picks one before production code.
- S7: two board views, rich cards (mockup B) and grouped list (mockup C), with a switcher between them; the choice is remembered per user. Due date, labels, checklist and drag and drop work in both.
- S8: "las columnas deberian poder reordenarse tambien, ahora mismo pareciera que si me deja hacer drag and drop pero no se puede mover de lugar una columna nueva."
- S9: "que el ancho de las columnas sea un poco mas pequeño para que quepan almenoz unas 8 columnas a la vista."
- S10: "La manera de agregar tarjeta y columna, (un input ahi al aire) no me agrada tanto, ayudame a mejorar esa experiencia."
- S11: "El arrastrar trajeta aqui, estaria bien que solo aparesca cuando intento hacer drag and drop de una tarjeta" (empty-column drop area).
- S12: "y estaria bien el que pudiera tambien reordenarla verticalmente en la misma columna."
- S13: "En el pequeño formulatio de agregar tarjeta o columnda, cerrarlo cuando pierda el foco" (card and column composers; buttons stay on one row).
- S14: "Lo mismo cuando este visualizando la tarea con su descripcion y demas" (the task dialog closes on an outside click).
- S15: color labels are created by the owner with name and color, and each board has its own ("Propias por tablero").
- S16: "estaria bien agregar un tema para vista cansada tipo amarillo calido configurable": a third theme, Cálido, next to Claro and Oscuro in the settings menu, with soft / medium / strong intensity; applies to the whole app, first paint included; text keeps AA contrast.
- S17: "ayudame a que esto este en un modal de configuracion, has un diseño desente con texto y descripcion de cada setting" (the sidebar settings popover).

## Tasks
- [x] B1 (S6) design system sync and 3 board mockups in `design/boards-redesign/` — inline — commit: d8b8df3
- [x] B2 (S1, S5) drag and drop: whole-card drag, animation, drop placeholder, usable empty columns, touch — commit: 6ffe440
- [x] B3 (S1, S7) cards view redesigned as mockup B — commit: ccce68f
- [x] B7 (S7) list view as mockup C and the view switcher, remembered per user — commit: 50727fe
- [x] B4 (S2) due date — commit: f2229a7
- [x] B5 (S3) color labels — commit: 945e5be
- [x] B6 (S4) checklist with progress — commit: 30b9949
- [x] B8 (S8) fix reordering of columns, including a newly added one; reproduce first — commit: 48ba14a
- [x] B9 (S9) narrower columns so at least 8 are visible; agree the target screen width first — commit: 09859d8
- [x] B10 (S10) better add-card and add-column experience, following the chosen proposal (artboards 04/05) — commit: 4878173
- [x] B11 (S11, S12) drop area only while dragging a card; vertical reorder inside a column — with the B8 worker — commit: d4ec8ca
- [x] B12 (agent finding) column count stays stale after deleting a task or moving it from the edit dialog; hidden rename inputs reuse the `task_name` id — commit: 96657db
- [x] B13 (S16) warm eye-comfort theme — commit: d2a8ae0
- [x] B14 (S17) settings modal with a title and description per setting — commit: 77db774

## Log
- L1 (user, verbatim, 2026-12-15, point 6): "6.- Ayudame a hacer un improvement sobre toda la seccion de tableros ya que siento que ahora mismo esta muy pobre, funciona como un MVP y el drag and drop no se siente natural. Quisiera tambien hacer atachments de imagenes. Tambien en las notas entonces de una ves imbestiga como hacer eso."
- L2 (user): approved splitting V6 into two deliveries, boards first and images second ("ok de acuerdo, adelante").
- L3 (owner answers): cards = "Fecha límite, Etiquetas de color, Checklist"; drag = "Toda la tarjeta"; design = "Maquetas primero".
- L4 (exploration): unnatural drag comes from native HTML5 drag (`forceFallback: false`), no animation/placeholder styles, handle-only dragging, empty columns without a drop area, fixed 280px columns. Constraint: `sortable_controller.js` documents a nested-Sortable bug under fallback mode; system specs use `spec/support/native_drag_helper.rb`. Reorder/move endpoints (`ids[]`, `column_id`, `head :ok`) stay.
- L5 (agent): B1 verified in the browser on the three artboards: a simulated drag moves a card between columns and leaves no leftover, a drag does not open the detail, a plain click does. design/boards-redesign/: A 01-carriles, B 02-tarjetas-ricas, C 03-lista-agrupada. Waiting for the owner's choice (S6) before production code.
- L6 (user, verbatim, choosing the mockup): "Me gusta la opcion B y C, pudiera ser que coexistieran las 2? haciendo que pueda cambiar entre una vista u otra?" Agent: yes; S7, B3 rewritten, B7 added (runs after B3); the per-user storage is the agent's default, told to the owner.
- L7 (agent): B2 done (route: worker, the context backstop fired). Stays on native HTML5 drag (avoids the nested-Sortable bug). Whole-card drag, drop placeholder, tilted preview, animation (off with reduced motion), empty-column drop area, touch delay, counts and Done style updated after a move. Worker full suite 952 examples / 0 failures, rubocop 160 clean; parent checked in the browser that a click on the card body opens the detail. Not exercised end to end: real touch and edge auto-scroll (configuration only); Firefox may not tilt the preview.
- L8 (agent): slice 1 (mockups, plan, drag and drop) ends at 1aee6ed plus this note; past the ~400 line target, delivery shape to be chosen when publishing. Native assess of B2 (base 9464045): medium, reviewDue false (under_budget).
- L9 (user, verbatim): "Nota para despues, las columnas deberian poder reordenarse tambien, ahora mismo pareciera que si me deja hacer drag and drop pero no se puede mover de lugar una columna nueva." Also: cards drag is approved by the owner ("ahora si se arrastra facilmente y se ve una animacion muy buena").
- L10 (user, verbatim): "Anota tambien que el ancho de las columnas sea un poco mas pequeño para que quepan almenoz unas 8 columnas a la vista." Agent: 8 readable columns depend on the window width (about 190px each on a 1920px window, about 115px on 1280px); settle the target before building.
- L11 (user, verbatim): "La manera de agregar tarjeta y columna, (un input ahi al aire) no me agrada tanto, ayudame a mejorar esa experiencia." Agent: two proposals, design/boards-redesign/04-agregar-en-el-lugar.html and 05-agregar-ventana.html; waiting for the choice.
- L12 (owner choice): "04 · En el lugar". B10 follows design/boards-redesign/04-agregar-en-el-lugar.html: card-like composer (Agregar, close, Más opciones; Enter adds and stays open, Esc closes), add-column trigger and composer at the end of the columns (replaces the header placement of mockup B).
- L13 (agent): B3 done (worker). Full suite 962 examples / 0 failures, rubocop 161 clean; parent checked the board in the browser at 1280px (5 columns at 250px, horizontal scroll). The add-column button sits in the header until B10 moves it.
- L14 (user, verbatim): "Revisa el reordenamiento de las columnas ya que no me deja moverlas libremente." Widens S8 to every column; forwarded to the B8 worker.
- L15 (user, verbatim, with a screenshot of the empty drop area): "[Image #1] El arrastrar trajeta aqui, estaria bien que solo aparesca cuando intento hacer drag and drop de una tarjeta, y estaria bien el que pudiera tambien reordenarla verticalmente en la misma columna."
- L16 (user, verbatim): "Cuando termibes ek todo actual, para hast aque te diga que continues". Agent reading: finish the work in progress (B8, B11), then stop; B10, B7, B4-B6, B9 wait for the owner.
- L17 (agent): B8 done: a column drag died after the first swap because nested task sortables were destroyed when Stimulus disconnected them mid-drag. B11 done: the drop area shows only during card drags; vertical reorder could not be reproduced as broken (5 new specs pass), no change for it. Full suite 972 examples / 0 failures, rubocop 161 clean. Owner to confirm the feel in their browser. PAUSED here.
- L18 (user, verbatim): "ok continua entonces". Resumes in the order B10, B7, B4-B6, B9. B10 detail decided by the agent: "Más opciones" opens a creation dialog with the typed name (nothing is created until it is saved).
- L19 (user, verbatim, with a screenshot showing "Más opciones" wrapped to a second row): "En el pequeño formulatio de agregar tarjeta o columnda, cerrarlo cuando pierda el foco [Image #1]". Forwarded to the B10 worker. Agent default: typed text is kept as a draft when closed by focus loss.
- L20 (user, verbatim): "Lo mismo cuando este visualizando la tarea con su descripcion y demas". Forwarded to the B10 worker. Agent default: unsaved edits survive an outside-click close as a draft; nothing is auto-saved.
- L21 (agent): B10 done with S13 and S14 (worker): inline composers, add-column slot at the end of the row, creation dialog (new route GET /columns/:column_id/tasks/new, scoped), close on focus loss / backdrop with in-memory drafts. Full suite 1039 examples / 0 failures, rubocop 163 clean, brakeman none. Not tested on real Safari or iOS. A composer with an error or a request in flight stays open on focus loss. Found two older defects (B12).
- L22 (agent): B7 done (worker): Tarjetas | Lista switcher, users.board_view (default cards, migration 20261228140000, dev DB migrated by the parent). Full suite 1064 examples / 0 failures, rubocop 165 clean, brakeman none. List rows hide the description, as in mockup C. A failed preference save is silent, like the note settings. Not tried on Safari or touch.
- L23 (agent): B12 done (worker): counts updated on delete and dialog move; rename inputs no longer repeat ids. Full suite 1074 examples / 0 failures, rubocop 166 clean, brakeman none.
- L24 (owner choice on labels): "Propias por tablero". Each label has a name and a color; labels belong to one board.
- L25 (agent): B4 done (worker): tasks.due_on (migration 20261229150000, dev DB migrated by the parent), local day from a time_zone cookie. Full suite 1120 examples / 0 failures, rubocop 170 clean, brakeman none. A page open past midnight keeps old labels until the next render.
- L26 (user, verbatim): "Una ves que acabes las tareas restantes y yo te apruebe los cambios ahora si mergea a main". Merge authorized only after the remaining tasks (B5, B6, B9, warm theme) AND the owner's approval of the changes; push not mentioned.
- L27 (user, verbatim): "tambien cuando los cambios ya esten en main haz push". Push of main is authorized right after the approved merge (L26).
- L28 (agent): B5 done (worker): labels and task_labels (migration 20261229180000, dev DB migrated by the parent), per board, scoped under the board routes. Full suite 1230 examples / 0 failures, rubocop 180 clean, brakeman none. Amber text is #7A460C for AA contrast.
- L29 (owner choices): B9 = "Angostas y que se ajusten" (about 200px columns, so about 8 fit on windows of 1920px or more, fewer on smaller ones). Warm theme = "Tercer tema con intensidad": Claro, Oscuro and Cálido in the settings menu, with soft / medium / strong.
- L30 (agent): B6 done (worker): checklist_items (migration 20261229200000, dev DB migrated by the parent). Emptying a stored item and saving removes it; 200 chars per item, 50 per task. Full suite 1272 examples / 0 failures, rubocop 186 clean, brakeman none. Known: saving a dialog that lists an item removed in another tab returns 404 with no friendly message.
- L31 (agent): B9 and B13 done (worker). Columns 188-260px: 8 fit at 1920px, 4-5 at 1280px. Cálido with Suave/Medio/Fuerte replaces the sun/moon button in the settings menu with three options; palette chosen by the agent. Full suite 1331 examples / 0 failures, rubocop 189 clean, brakeman none. Signed-out floating button does not cycle back to Cálido; public/ error pages are not themed.
- L32 (user, verbatim, with a screenshot of the settings popover): "ok ayudame a que esto este en un modal de configuracion, has un diseño desente con texto y descripcion de cada setting [Image #1] ahora mismo cumple pero visualmeente puede mejorar." Agent: two proposals in design/settings-modal/ first; goes into this branch before the merge, which stays unapproved.
- L33 (owner choice): settings modal "A · Con secciones" (design/settings-modal/01-secciones.html).
- L34 (agent): B14 done (worker). Full suite 1344 examples / 0 failures, rubocop 189 clean. The sidebar button's name is now Configuración. CI has not run on this branch (GitHub runs it on push to main and on pull requests).
- L35 (owner): approved the branch ("ok se ve genial, creo que cumple bien"; then chose "PR primero, merge si el CI pasa"). Updated bootsnap, crass, kamal, nokogiri, rdoc, rubyzip and simplecov for new advisories; full suite 1344 / 0 with them. CI speed-up follows as its own PR ("ok entonces cuando puedas has el cambio que propones"); local test run stays unchanged ("No, dejalo asi como esta en local").
