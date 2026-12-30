# Data loss and stale data audit
Branch `fix/data-loss`, stacked on `fix/editor-back-stale-text` (PR #21). Finding ids below are the specs (S = finding id).
Audit: read-only, reproduced in headless Chrome on commit 6e9cc86 (agent: gentle-ai-verify).

## Specs
Each finding's "Steps" column must no longer lose, overwrite or misshow data.

## Data loss

| ID | Steps → what you see | Evidence | Root cause | Smallest fix | Fix risk |
|---|---|---|---|---|---|
| **A1** | Type in a note, then: click its own link, change the sort order, reload, leave and return on a slow network, or type while the cached preview shows | Old text on screen. DB went `hola` → `X`. Preview case: `hola nuevo` → `holaX` | The page is rendered before the leave-save lands, and the editor trusts it (`editor_controller.js:978`, flush at `:1029`) | Keep the latest document and the ones it replaced in `sessionStorage`. On mount, if the server sent a replaced one, use the latest | Medium: clear it on logout. Prototype tested, see below |
| **A2** | The body save on leaving fails (500) | No message. Back shows the text with "Guardando…" stuck; reload shows it empty | A failure after teardown is dropped (`:1040`, `:1072`) | Same as A1, plus restore as "unsaved" | Medium |
| **A3** | Log out and in again in another tab, keep typing in the old one | "Reintentando…" on every edit, but it never succeeds. Reload loses everything | Old CSRF token reused (`:1113`) | A1 keeps the text. Also fetch a fresh token and retry once on 422 | Medium: check it is the same user |
| **B1** | Type a title, reload or close the tab | DB keeps the old title, no request sent | `autosave_controller.js` has no `pagehide` flush | Add one with keepalive | Low |
| **B2** | Two title saves, the first one delayed | DB: `Uno Dos` → `Uno` | Cancelling a request does not stop the server (`:48-53`) | One save at a time, queue the next | Low |
| **B3** | The title save on leaving fails | DB old, no message; never retried after Back | `flush()` marks it saved before the answer (`:78-79`) | Mark it only on success; retry or show an error | Low |
| **B4** | Title save fails, click the field again, leave | Never sent | `focus()` records the unsaved text as the original (`:43-46`) | Do not re-record while unsaved | Low |
| **C1** | Session expired: save a task dialog (edit or new) | "Content missing". After logging in again the draft is gone | The login page (200) counts as success (`task_draft_controller.js:55`, `dialog_controller.js:49`) | Treat a redirected response as failure; keep the dialog | Low |
| **C2** | Session expired: press Enter in a title or a card composer | Login page. Title, pending body and card name lost | Turbo follows the login redirect | Intercept redirected responses and show "Inicia sesión" | Medium |
| **D1** | Save a dialog listing a checklist item or label deleted elsewhere (404), or a 500 | "Content missing". On the checklist case, reopening the card restored the draft; a reload loses it | `tasks/show.html.erb:15` lacks the `checkResponse` that `tasks/new` has; the 404 comes from `tasks_controller.rb:122,169` | Add `checkResponse`; ignore missing items and labels | Low |
| **D2** | A title or sidebar rename gets an error | 500: whole page replaced. Stale token: page returns to the old title with no message, and the unsaved body is lost too. DB error: sent to `/` | Turbo renders failed form pages; `write_failure_handling.rb:51` redirects | Shared failed-response handler on inline forms, with a message | Medium |
| **E1** | Save task 1 (slow), close it, type in task 2 | Task 2's dialog disappears with its text | The response empties whichever dialog is open (`tasks_controller.rb:283`; same at `:63`) | Close only the matching task's dialog | Low |
| **E2** | Add a column (slow), type the next name | Second name wiped | The whole composer is replaced (`columns_controller.rb:53`) | Keep the composer, as cards do | Low |
| **E3** | Rename a column with a half-typed card in it, or a folder with a half-typed note rename | Typed text wiped; the folder also collapses | Whole block replaced (`columns_controller.rb:66`, `folders_controller.rb:33`) | Replace only the header | Low |
| **E4** | A late response arrives while you type a title or card rename | Field closes; later keys go nowhere | `notes_controller.rb:179`, and the card replace | Skip the replace while that field is being edited | Low |
| **E5** | Keep typing in a dialog after pressing Guardar (slow) | Later text lost | The dialog stays editable while saving | Disable the fields while saving | Low |
| **F1** | Edit a task dialog, then browser Back or reload | Edits gone, no notice. Back then Forward shows a broken, non-modal dialog | Drafts are kept only on an outside click or submit; the dialog ignores `turbo:before-cache` | Keep the draft and close on `before-cache`; warn on reload | Low |
| **F2** | "Más opciones" while offline | Nothing opens, name erased | `composer_controller.js:165` clears before loading | Clear only after the dialog loads | Low |
| **F3** | Draft a name in the dialog, close outside, rename the card inline, reopen, Guardar | Newer name overwritten by the draft | Drafts store no original value (`task_draft_controller.js:70`) | Store the original; skip a field that changed since | Low |
| **F4** | Drag a card (slow), open it at once, Guardar | Card returns to its old column | The dialog always sends its column (`tasks_controller.rb:298`) | Send the column only if changed | Low |
| **F5** | Rename a label without "Aplicar", then Guardar; or apply two labels quickly | Text dropped silently | Label fields are not in the form; `labels_controller.js:46` ignores the second | Warn or apply on Guardar; queue the second | Low |
| **G1** | Delete the folder of the open note, or the open board | The page stays. Typing in the note cannot be saved | `destroy` does not clear the panel (`folders_controller.rb:52`, `boards_controller.rb:74`) | Send the empty state, as note deletion does | Low |
| **G2** | Change the board view twice quickly, or the view or font offline | Screen shows one value, DB another, no message | `settings_controller.js:60` ignores order and failures | Queue saves; revert with a message | Low |

## Stale display

| ID | Steps → what you see | Root cause | Smallest fix |
|---|---|---|---|
| **H1** | Rename a note, press Back: the sidebar shows the old title (heading correct on the renamed note) | The snapshot is older than the rename | `Turbo.cache.clear()` after a rename stream (low risk) |
| **H2** | Rename the folder or board you have open: breadcrumb, heading and tab title stay old | Only the sidebar row is updated (`folders_controller.rb:33`, `boards_controller.rb:56`) | Also update the heading and breadcrumb (low risk) |
| **H3** | A title save cancels a slow navigation | Turbo drops the visit when a form submits | Save the title with `fetch` (medium risk; also helps B2, C2 and D2) |
| **H4** | Sidebar rename offline: no message (the text stays in the field) | No failure handler | Same handler as D2 |
| **H5** | Drag after a card was added in another tab: "Inténtalo de nuevo", still without the new card | The server requires the exact card list | Reload the board on 404 |

## Needs the version-conflict design
- **Same note in two tabs or devices:** the last save wins (DB `desde B` → `A`).
- **Same task in two tabs:** saving only a new name restored the old description and column. Sending only changed fields would reduce this.
- **H5** could join this work.

I found no version-conflict plan in the committed `odd/tasks` files.

## Fix order
1. **A1–A3:** the `sessionStorage` prototype (25 added lines, scratch only) corrected all six A1 cases, and reload recovered the text in A2 and A3. A newer save from another tab still won. The existing history, autosave and save-failure specs passed. After Back and leaving again, A2's text was still not in the DB, so it needs the "unsaved" part.
2. **B1–B4 and H3:** one rewrite of title saving.
3. **C1, C2, D1, D2, H4:** one shared handler for failed and redirected responses.
4. **E, F, G, H:** small separate fixes.

## Unconfirmed or no failure found
- **Older body save landing last:** Chrome sends same-address requests in order, so it did not happen. The server would accept it (it did with a different query string). Safari and Firefox are untested.
- **Worked correctly:** closing a tab with a 72 KB note, body text typed offline followed by navigation or reload, hard Back, a composer draft after Back/Forward, a title with a click on its own link, and drag with an expired session (error shown and reverted).
- **By design:** new-folder and new-board drafts are discarded when you leave the field; Cancelar, × and Esc discard dialog edits.
- **Not tested:** theme across tabs, List view beyond its switch, touch, search and sidebar width.

## Tasks
- [x] T1 (A1, A2, A3) note body survives leaving, reloading, failed saves and an expired session — commit: 3e187bb
- [x] T2 (B1, B2, B3, B4, H3) title saving rewritten: ordered, retried, flushed on pagehide — commit: d99f2c2
- [x] T3 (C1, C2, D1, D2, H4) failed and redirected responses keep the typed text and say so — commit: 557b4d5
- [x] T4 (E1-E5, F1-F5) late responses and drafts never replace what is being typed — commit: 67f6a07
- [x] T5 (G1, G2, H1, H2, H5) stale screens after delete, rename and settings — commit: f30c325
- [x] T6 version conflict control for the same note or task in two tabs or devices; reuse the design of odd/tasks/mcp-server.md (branch mcp-server), tasks T1.2, T1.3 and T1.6 — commit: bdce505

## Log
- L1 (user, verbatim): "Ok ayudame a hacer una auditoria de mi pagina para detectar estas fallas y resolverlas de una"
- L2 (owner choice on two tabs): "Incluirla al final".
- L3 (agent): T1 done. Full suite 1393 / 0 before the review fixes; editor specs 230 / 0 after them. Review approved. Left for T6: a first save with a valid token can still overwrite text saved in another tab.
- L4 (agent): T2 done; title saves carry the expected titles and the server answers 409 instead of overwriting. Review approved. Left: an unsettled title of a deleted note keeps retrying (R4-002); reverting to the stored title and closing while an older save is in flight can still lose the revert.
- L5 (agent): T3 done, review approved (profile nan-claude-hybrid-critic; DeepSeek had exhausted its output on the reliability lens). Minor follow-ups: deleted-id check reveals whether a foreign id exists (R1-001); retry examples assert the database before the answer is handled (R3-001); text edited during a token renewal can stay in the composer (R3-002); token renewal has no timeout (R4-001).
- L6 (agent): T4 done. The correction for a late failed save added a file outside the reviewed scope; the owner authorised recovering the review (actor and reason recorded), and the successor review-2eb035750bdc6999 was approved. Full suite last run before the correction: 1559 / 0. Minor follow-ups: a late sidebar rename can replace a sent but unconfirmed title (R3-001); form turned invalid during a label hold keeps the draft (R3-002); label requests have no timeout (R4-001); re-choosing the original column after a lost answer is ignored (R4-002).
- L7 (agent): T5 done, review approved. Full suite 1592 / 0. Minor follow-ups: half-typed renames are not restored by Back after a sidebar change (R3-001); a board view save failing after leaving can show the unsaved view on Back (R3-002); queued preference lost on close while a save hangs (R4-001); a drag accepted during a board reload can be shown undone (R4-002).
- L8 (agent): T6 scope: detect the conflict and let the user choose; no revision history (that stays in the MCP plan, T1.1/T1.4/T1.7).
- L9 (agent): T6 done, review approved; all six fix tasks closed. Full suite 1633 / 0, rubocop 208 clean, brakeman none. Minor follow-ups include: same-editor saves arriving out of order (R1-001), duplicated tab sharing an editor id (R1-002), notice after account switch (R1-003), a restored card draft putting untouched fields over newer ones (R3-001), note tabs open across the deploy get 409 until reloaded (R4-001).
