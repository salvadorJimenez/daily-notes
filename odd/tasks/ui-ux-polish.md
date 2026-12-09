# UI/UX polish across the whole app
Branch `ui-ux-polish` (off main). Fix visible spacing/layout/contrast defects found in a UI review; CSS/markup only, no behavior or data changes.
Verify with: `bundle exec rubocop`, `bin/rspec`, and a visual pass in the browser (dev user `design-review@example.test`, throwaway, delete at the end).

## Specs
- S1: "ayudame a revisar temas de diseño UI/UX en toda la aplicacion, pareciera que hay detalles de diseño que pueden ser mejorables, ejemplo ek checkbox de recordarme esta muy pegado a el input, asi veo que ocurre con otras partes de la app en si, ayudame a revisar todo para que tenga un buen sentido y diseño."
- S2: Auth screens (login, sign up, forgot password, reset password, confirmation) have consistent vertical spacing: fields, remember-me row and submit button are separated; icons are sized to their wrappers. (Done: T1.)
- S3: Global layout is sane: no default 8px body margin, `box-sizing: border-box` everywhere, `html/body/.main-panel` have an explicit background and text color from the theme tokens (in dark mode the main panel currently renders white-on-white), the app shell fits the viewport without double scroll.
- S4: Flash messages do not push the app shell down and meet WCAG AA contrast (notice and alert); destructive confirm button meets AA contrast.
- S5: `--color-tertiary` / `--color-muted` are not used for readable text (labels, "+ Agregar ..." actions, Done-column cards, section labels, empty-state text); use `--color-secondary` or darker.
- S6: Structural fixes: `turbo-frame { display: block }`, svg icons `display: block; flex-shrink: 0`, popover/context-menu panels are not clipped by scroll containers, modals have `max-height` + `overflow: auto`, auth card does not clip on short viewports and has mobile padding, theme toggle does not overlap content.
- S7: Interaction polish: row actions visible on `(hover: none)`, hit targets >= 32px, `:disabled` / submitting state styling, `:focus-visible` on buttons, `::placeholder` rule, `accent-color` on checkboxes.
- S8: Empty states with Spanish copy for: empty column, empty board, empty NOTAS and TABLEROS sidebar sections, empty note. Sidebar logout copy is Spanish ("Cerrar sesión"). Skip-link target `<main id="main-panel">` gets `tabindex="-1"`.
- S9 (needs user go-ahead before starting): normalize spacing scale (4/8/12/16/24/32), radius scale (6/8/12), font-size one-offs, label style conflict, long-text overflow rules.

## Tasks
- [x] T1 (S2) auth screens spacing/icons/checkbox — route inline — commit "fix(auth): restore vertical rhythm..." (native review approved, lens readability)
- [x] T2 (S3, S4, S5) P1 global layout + contrast — route worker — commit: "fix(ui): add global reset, themed base background..."
- [ ] T3 (S6, S7) P2 structural + interaction polish — route worker — commit: pending
- [ ] T4 (S8) P2 empty states + copy (views + css) — route inline/worker — commit: pending
- [ ] T5 (S9) P3 scales and overflow — BLOCKED on user go-ahead — commit: pending

## Audit evidence (read-only explorer, 26 findings; items verified live marked V)
P1: 1 no reset, body margin 8px, `.app-shell{height:100vh}` => page taller than viewport (V: docH 403 > vh 330); 2 width:100% inputs w/o border-box overflow (`notes_crud.css:18-27`, `note_editor.css:222-231`, `auth.css`, `notes_crud.css:204-212`); 3 `.flash` in normal flow above shell (`layouts/application.html.erb:42-46`) (V: shellTop 65); 4 flash contrast `auth.css` `.flash-notice` #22C55E/white ~2.2:1, `.flash-alert` ~3.8:1; 5 tertiary as text: `board_view.css:196-204,231-243,164-166`, `note_editor.css:278-288`, `sidebar.css:130-136,360-366`; 6 `.delete-dialog__confirm` `notes_crud.css:175-183` error bg + white ~3.8:1; NEW V: html/body/.main-panel have no background, body color white on dark OS => white on white.
P2: 7 `turbo-frame`/`.block-frame` unstyled (inline); 8 svg inline baseline gap (`shared/_sidebar.html.erb:10-11`, `folders/_folder.html.erb:11-12`); 9 `.context-menu__panel` (`notes_crud.css:64-77`) clipped by `.sidebar-section{overflow-y:auto}` / `.board-view{overflow-x:auto}`; 10 hover-only actions (`sidebar.css:203-211,304-311`, `board_view.css:90-96,176-183`); 11 hit targets <32px (`notes_crud.css:41-52`, `sidebar.css:216-228,347-354`, `note_editor.css:196-203,62-69`, `task_detail.css:40-48`); 12 modals no max-height (`task_detail.css:15-22`, `notes_crud.css:112-121`); 13 auth card clips on short viewports (`auth.css` `.auth-screen`); 14 `--color-muted` as text/border (`board_view.css:168-170,240-241`); 15 `.theme-toggle` fixed top/right overlaps content, invisible hover (`auth.css` theme-toggle); 16 missing empty states (`columns/_column.html.erb:60-66`, `boards/show.html.erb:30-37`, `shared/_sidebar.html.erb:25-29,45-49`, `notes/_editor.html.erb:20-27`); 17 no `:disabled`/submitting styles.
P3: 18-24 spacing/radius/font-size/button-height scales, placeholder/focus-visible, unstyled checkboxes (`note_editor.css:245-249`), long-text overflow (`board_view.css:21-25`, `notes_crud.css:133-137`, `note_editor.css:100-106,186`); 25 English "Log out" (`shared/_sidebar.html.erb:60`); 26 skip-link target not focusable (`layouts/application.html.erb:26-27,55`).

## Log
- L1 (user, verbatim): "[Image #1] ayudame a revisar temas de diseño UI/UX en toda la aplicacion, pareciera que hay detalles de diseño que pueden ser mejorables, ejemplo ek checkbox de recordarme esta muy pegado a el input, asi veo que ocurre con otras partes de la app en si, ayudame a revisar todo para que tenga un buen sentido y diseño. [Image #2]" (images: login and forgot-password cards with no spacing between fields/checkbox/button)
- L2: T1 done inline: root cause `.auth-card__body` gap never reached the `<form>` child; hardcoded 24px svg overflowed 16px wrapper. Native review approved (readability).
- L3: Live verification found extra P1: html/body/.main-panel have no background; with OS dark mode the main panel is white with white text.
- L4: T2 done by worker, verified by parent: rubocop clean, rspec 457/0, live check body margin 0, main panel dark bg, no document overflow. Worker flagged: .flash (fixed top-center) may overlap fixed .theme-toggle on narrow viewports (T3); .context-menu__option--destructive uses error as text 3.76:1 and .checklist-item--checked uses tertiary text (T3).
