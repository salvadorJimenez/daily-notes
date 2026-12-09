# Notes/sidebar improvements (8 requested changes)
Branch `notes-sidebar-improvements` (off main after merge 32d2057). Small UX fixes and features on the sidebar, flash, delete dialog and note editor.
Verify with: `bundle exec rubocop`, `bin/rspec`, live check in the browser as `dev@example.test` / `Test1234` (development seed user).

## Specs
- S1: "Estaria bien que estas notificaciones desaparecieran en unos segundos." (the flash notification, e.g. "Signed in successfully.")
- S2: "La seccion de Notas y Tableros Me gustaria que quedaran fijas, ahora mismo cuando minimizo un tablero se va hasta abajo." and "mira tableros y notas minimizados rompe los estilos" (both sections collapsed: layout breaks, the + buttons float in the middle)
- S3: "Cuando le doy en crear carpeta, abre el input de creacion de la carpeta pero si me arrepiento ese ahi se queda, estaria bien que mientras tengo el focus ahi, estubiera el input pero si me salgo de ahi cierre ese input. Lo mismo pasa en los tableros."
- S4: "Cuando elimino una nota esta bien que me pregunte, pero estaria cool que hubiera una opcion para que no me pregunte de nuevo."
- S5: "Cuando doy click a una nota el folder donde vive esa nota se cierra"
- S6: "Estaria genial que hubiera una opcion para ordendar las notas"
- S7: "Estaria genial que hubiera un buscador para encontrar una nota rapidamente."
- S8: "Este cambio es algo grande pero ya no se si me convence el estilo de bloques de la nota. Me gustaria que ahora se mantenga simple, y que no se vea como un input el bloque de parrafo. Algo mas parecido a un word estaria genial."

## Tasks
- [x] T1 (S1) flash auto-dismiss — route inline — commit: "feat(ui): auto-dismiss flash notifications"
- [x] T2 (S2) sections fixed layout when collapsed — route inline/worker — commit: "fix(sidebar): keep NOTAS and TABLEROS in fixed slots when collapsed"
- [ ] T3 (S3) close inline create input on blur (folders and boards) — route inline — commit: pending
- [ ] T4 (S5) keep the note's folder open after clicking a note — route inline — commit: pending
- [ ] T5 (S4) "don't ask again" option on delete confirmation (notes only, per-user DB preference, re-enable possible) — route worker — commit: pending
- [ ] T6 (S6) sort notes by name A-Z/Z-A, newest created, last modified; choice remembered per user (DB) — route worker — commit: pending
- [ ] T7 (S7) note search box in the sidebar, server-side, matches title AND block content — route worker — commit: pending
- [ ] T8 (S8) continuous Word-like document: paragraph without input look, Enter creates the next paragraph block — separate stage, own commits — route worker — commit: pending

## Log
- L1 (user, verbatim): "Ok todo bien con los cambios de diseño UI, creo todo se arreglo, ayudame a mergear estos cambiosa main y despues continuemos con unos cambios. Pequeños cambios: 1.- Estaria bien que estas notificaciones desaparecieran en unos segundos. [Image #1] 2.- La seccion de Notas y Tableros [Image #2] Me gustaria que quedaran fijas, ahora mismo cuando minimizo un tablero se va hasta abajo. [Image #3] y mira tableros y notas minimizados rompe los estilos [Image #4] 3.- Cuando le doy en crear carpeta, abre el input de creacion de la carpeta [Image #5] pero si me arrepiento ese ahi se queda, estaria bien que mientras tengo el focus ahi, estubiera el input pero si me salgo de ahi cierre ese input. Lo mismo pasa en los tableros. 4.- Cuando elimino una nota esta bien que me pregunte, pero estaria cool que hubiera una opcion para que no me pregunte de nuevo. [Image #6] 5.- Cuando doy click a una nota el folder donde vive esa nota se cierra [Image #7] [Image #8] 6.- Estaria genial que hubiera una opcion para ordendar las notas 7.- Estaria genial que hubiera un buscador para encontrar una nota rapidamente. 8.- Este cambio es algo grande pero ya no se si me convence el estilo de bloques de la nota. Me gustaria que ahora se mantenga simple, y que no se vea como un input el bloque de parrafo. Algo mas parecido a un word estaria genial."
- L2: ui-ux-polish merged to main (32d2057), rubocop clean, rspec 457/0. Screens in the images: flash "Signed in successfully." persists; with TABLEROS collapsed the section jumps to the bottom of the sidebar; with both collapsed the "+" buttons float mid-sidebar with no labels visible; "Nueva carpeta" inline input stays open; delete dialog '¿Eliminar "Sin título"?'; folder "Notas Persona…" expanded then collapsed after clicking a note.
- L3 (user decisions, via questionnaire): #4 "Por usuario (base de datos), solo notas"; #6 "Nombre, creación y modificación + recuerda tu elección"; #7 "Caja en el sidebar, busca en título y contenido"; #8 "Documento continuo: Enter crea el siguiente párrafo".
- L4 (agent decision, S1): notices disappear after ~5s, alerts after ~8s (alerts stay longer so errors can be read); pausing on hover; flash stack marked data-turbo-temporary so Turbo cache never replays it.
- L5: T1 done (RED->GREEN: flash_markup_spec + flash_dismissal_spec; CSS animation 5s notice / 8s alert, pause on hover/focus, data-turbo-temporary). T2 done (RED->GREEN in app_shell_spec; fixed 50/50 slots, collapsed section pinned to top of its slot; openspec/specs/app-shell requirement rewritten because it contradicted the new behavior). Interpretation of S2 "quedaran fijas": headers never move when either section collapses; alternative (stack compactly) not chosen. Suite 461/0, rubocop clean, live metrics verified.
