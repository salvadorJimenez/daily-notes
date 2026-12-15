# Design Brief — Notes & Boards (Rails app)

## 1. Product overview

A personal productivity webapp built primarily in Rails (Hotwire: Stimulus + Turbo Streams + SortableJS), combining:

- A **Notion-style continuous note editor** — notes organized in flat folders, each note ONE continuous rich-text document (headings, paragraphs, bullet lists, checklists, tables, colored callouts and code blocks, driven by a `/` command menu), with no draggable or reorderable sections: moving content is cut and paste inside the document.
- A **Trello-style kanban task tracker** — multiple boards, each with user-defined, unlimited, addable/reorderable columns (e.g. To Do / In Progress / Done as a starting example, not a fixed set) and draggable task cards.

Target platform: **webapp, desktop-first** (single user today, multi-user-ready data model).

## 2. Design type classification

Per OpenPencil's design-type taxonomy, this is a **data-rich workspace**: sidebar + content panels, desktop width 1200–1440, height 0 (auto-expand where content scrolls), 2–5 sections per screen. No marketing chrome (no hero/footer) — every screen is a real UI screen.

## 3. Style guide

Base: `nordic-frost-light` (calm, accessibility-first, soft radii, slate-blue accent) — closest existing preset to a Notion-like aesthetic. Feed this block directly into `design_skeleton`'s `styleGuide` param on every screen for visual consistency:

```json
{
  "palette": {
    "background": "#F5F7FA",
    "surface": "#FFFFFF",
    "inset": "#EDF0F4",
    "text": "#1E293B",
    "secondary": "#475569",
    "tertiary": "#94A3B8",
    "accent": "#64748B",
    "accentHover": "#475569",
    "border": "#E2E8F0",
    "success": "#22C55E",
    "warning": "#EAB308",
    "error": "#EF4444"
  },
  "fonts": { "heading": "Atkinson Hyperlegible", "body": "Atkinson Hyperlegible" },
  "aesthetic": "calm Nordic-minimal workspace — soft 8-12px radii, generous whitespace, muted slate-blue accent, no decoration, function over flourish"
}
```

Icon set: **Lucide**, outline style, 16px in sidebar/lists, 20-24px for headers/actions.

### Selectable note typography

Like Notion, each **Note** can switch its body/heading typeface between three families (default: Sans). This is a per-note preference, not a global/workspace setting.

| Option | Font | Rationale |
|---|---|---|
| **Sans** (default) | `Atkinson Hyperlegible` | Matches the base style guide — clean, modern, accessibility-first. |
| **Serif** | `Lora` | Warm, classic reading serif — closest free equivalent to Notion's serif option. |
| **Mono** | `JetBrains Mono` | Technical/code feel, good ligature support, the standard dev-tool mono. |

All three are free Google Fonts with 400/700 weights available — no licensing setup needed. Data model implication: `Note.font_family` (enum: `sans`/`serif`/`mono`, default `sans`) — scoped per-note like Notion, not per-workspace.

### Dark mode

All 6 mockups (App Shell, Note Editor, Kanban Board, Task Detail, Context Menu, Delete Confirmation Dialog) were retrofitted from hardcoded hex fills to `$variable` references, with a `Color Scheme` theme axis (`Light`/`Dark`) defined via OpenPencil's `set_themes` + `set_variables`. Any new screen should follow the same pattern — reference `$tokenName`, never hardcode hex — so it inherits both themes automatically.

| Token | Light | Dark | Usage |
|---|---|---|---|
| `background` | `#F5F7FA` | `#0F172A` | Page/canvas background |
| `surface` | `#FFFFFF` | `#1E293B` | Cards, sidebar, modals |
| `inset` | `#EDF0F4` | `#26344A` | Input backgrounds, table stripes |
| `text` | `#1E293B` | `#F1F5F9` | Primary text |
| `secondary` | `#475569` | `#CBD5E1` | Body/secondary text |
| `tertiary` | `#94A3B8` | `#64748B` | Captions, placeholders |
| `muted` | `#CBD5E1` | `#475569` | Decorative/very low-emphasis icons, dashed borders |
| `accent` | `#64748B` | `#94A3B8` | Primary actions, active states — **brightened in dark mode** for contrast against a dark background |
| `accentHover` | `#475569` | `#CBD5E1` | Hover/pressed state |
| `onAccent` | `#FFFFFF` | `#0F172A` | Text/icons placed on top of accent- or error-filled buttons — **flips to dark** in dark mode since `accent`/`error` both lighten |
| `border` | `#E2E8F0` | `#334155` | Card borders, dividers |
| `success` | `#22C55E` | `#4ADE80` | Positive states |
| `warning` | `#EAB308` | `#FACC15` | Pending/alert states |
| `error` | `#EF4444` | `#F87171` | Destructive actions, delete confirmations |

Key gotcha worth documenting: `accent` and `error` are both used as filled-button backgrounds AND as brightened dark-mode foreground colors. Because both get lighter in dark mode (for contrast against the dark background), the text placed on top of accent/error-filled buttons must flip from white to near-black (`onAccent`) — a naive "just brighten everything" approach would leave white text on a now-light button background, breaking contrast. Rails/CSS implementation should mirror this: don't invert colors mechanically, invert per-token with contrast checked in both directions.

**Rails/Hotwire implementation**: CSS custom properties for every token above (`--color-background`, `--color-accent`, etc.), driven by `prefers-color-scheme: dark` as the default, with a manual override toggle persisted in a **cookie** (not just `localStorage`) so the correct theme class can be rendered server-side on first paint — avoids a flash of the wrong theme on load.

## 4. Information architecture

```
App
├── Sidebar (persistent, 260px)
│   ├── Notas (section)
│   │   └── Folder → Notes (flat, one level, no nested pages)
│   └── Tableros (section)
│       └── Board (flat list)
├── Note Editor (main panel when a note is selected)
│   └── ONE continuous document: title + rich text
│       (headings · paragraphs · lists · checklists · tables ·
│        callouts · code blocks, via the / command menu)
└── Board View (main panel when a board is selected)
    └── Columns: To Do | In Progress | Done → Task cards
        └── Task Detail (modal, on card click)
```

## 5. Screens (one `design_skeleton` call each)

### Screen 1 — App Shell (Sidebar)
- **Root frame**: `App Shell`, 1440×900, horizontal layout.
- **Sections**:
  1. `Sidebar` — vertical, ~260px, surface background, right border. Contains:
     - App/workspace name at top (fixed height)
     - A flexible middle region (fills remaining height between the workspace name and the pinned user row) split into exactly two independent, **collapsible, height-capped** regions:
       - `NOTAS` region — overline label + `chevron-down`/`chevron-right` collapse toggle (same chevron affordance already used on individual folder rows, now also on the section header itself) + the folder/note list. **Capped at `max-height: 50%`** of the flexible middle region, with its own `overflow-y: auto` — once content exceeds the cap, it scrolls internally rather than pushing `TABLEROS` down or off-screen. Collapsed state shows only the header row.
       - `TABLEROS` region — identical pattern: overline label + collapse chevron + board list, independently capped at `max-height: 50%`, independent scroll.
     - **Implementation: CSS Grid, not flex-grow or a static `max-height`**. The middle region is `display: grid; grid-template-rows: 1fr 1fr;` when both sections are expanded — this gives an exact, content-independent 50/50 split (satisfies "never more than half" trivially, since 1fr+1fr = 100% split evenly), with each row's own `overflow-y: auto; min-height: 0` for internal scroll. When either section is collapsed (a `.collapsed` class toggled by the existing Stimulus controller, same one driving the row's chevron), the grid template swaps via a CSS `:has()` selector — `.sidebar-middle:has(.notas.collapsed) { grid-template-rows: auto 1fr; }` (NOTAS shrinks to just its header, TABLEROS expands to fill the freed space) and the mirror rule for TABLEROS collapsed; both collapsed → `grid-template-rows: auto auto`. This needs **no JS height recalculation** — Stimulus only toggles the `.collapsed` class, the grid reacts on its own. (Earlier draft of this section proposed a static `max-height: 50%` with no reflow when collapsed — corrected after review: a collapsed section should free its space for its sibling, which a static percentage cap cannot express, but a `:has()`-driven grid template can.)
     - Bottom: user row (icon `circle-user-round` + name), pinned to bottom, fixed height, outside the flexible middle region.
  2. `Main Panel (placeholder)` — fill remaining width, empty/neutral background, can reuse Screen 2's content when composing the real app, but for this frame keep it a simple placeholder panel with a centered "Select a note or board" empty state.
- **Documented states** (see Screen 10 for the mocked-up variants): NOTAS with enough folders to hit its 50% row and show its internal scrollbar/cutoff; NOTAS collapsed with TABLEROS visibly expanded to fill the freed space (not a fixed 50% anymore in this state).

### Screen 2 — Note Editor
- **Root frame**: `Note Editor`, 900×0 (auto-height), vertical layout, padding 32/36.
- **Sections**:
  1. `Header` — note title as large bold text (Title 1/Display scale), editable-looking (no visible input chrome, just large text).
  2. `Continuous document` — one rich-text surface (Tiptap/ProseMirror), vertical flow of blocks with no drag handles and no per-block chrome:
     - Paragraphs: body-sized text.
     - Headings: bold, larger text (H1-H3 only, no free font sizes).
     - Checklist: rows with a real checkbox each (checked item uses strikethrough + muted color).
     - Bullet list: disc bullets.
     - Table: 3×3 grid, inset header cells, thin borders, Tab between cells.
     - Callout: full-width colored panel (info/success/warning/error) with an emoji in a left gutter.
     - Code block: monospace snippet on an inset background, whitespace preserved.
  3. `Command affordances` — a floating formatting bar over a text selection (Negrita/Cursiva/Tachado, Título 1-3, Texto normal) and a `/`-triggered command menu (Título 1-3, Texto normal, Lista con viñetas, Lista de tareas, Bloque de código, Tabla, /info /exito /advertencia /error, /emoji). No "+ Agregar bloque" picker and no drag handles — the note has no reorderable sections.

### Screen 3 — Kanban Board
- **Root frame**: `Kanban Board`, 1200×0, horizontal layout, padding 32/36, gap 24.
- Columns are **user-defined and unlimited** (no fixed set) — the board shown here has 3 example columns (To Do / In Progress / Done) to illustrate the pattern, but the layout must read as open-ended, not hardcoded.
- **Sections**:
  1. `Column - To Do` — header row (name + count badge + `more-horizontal` overflow icon for rename/delete) + vertical stack of 2-3 task cards.
  2. `Column - In Progress` — same pattern, 2 cards.
  3. `Column - Done` — same pattern, 2 cards (task name uses strikethrough or muted tone to signal completion).
  4. `Add Column Affordance` — a slim column-width control at the end of the row: `plus` icon + "Agregar columna" text, ghost/dashed border styling, same height as column headers, signaling the user can append more columns.
  - Each **task card**: surface background, border, 10px radius, subtle shadow, padding 16px — task name (bold, Title 3) + one-line description preview (Body, secondary color) below.

### Screen 4 — Task Detail (modal)
- **Root frame**: `Task Detail`, 480×0 (auto-height), vertical layout, padding 24, surface background, 12px radius, shadow (modal card look).
- **Sections**:
  1. `Header` — "Editar tarea" label (Title 2) + close (`x`) icon top-right.
  2. `Form` — Name field (labeled input look, inset background), Description field (labeled textarea look, taller inset background, 3-4 lines tall), Column field: a dropdown/select control listing the board's current columns (not a fixed segmented control, since columns are user-defined) with a chevron-down icon, showing the task's current column selected.
  3. `Footer` — right-aligned "Guardar" primary button (accent background, white text, 8px radius) + "Cancelar" secondary/ghost button.

### Screen 5 — Log In
- **Root frame**: `Log In`, 1440×900, `background` fill, content centered (both axes) — this and every auth screen below reuse the shared **Auth Card** component (see §9), no Sidebar/App Shell chrome.
- **Auth Card contents**: workspace wordmark (small, top of card) → heading "Iniciar sesión" (Title 1) → Email field (leading `mail` icon) → Password field (leading `lock` icon, trailing `eye`/`eye-off` toggle icon) → "Recordarme" checkbox row (reuses the `square`/`square-check-big` checkbox pattern from Screen 2) → primary button "Iniciar sesión" (full card width) → secondary links, centered, stacked with 8px gap: "¿Olvidaste tu contraseña?" and "¿No recibiste las instrucciones de confirmación?" (both `accent`-colored text, no underline, hover underlines).
- No "Crear cuenta" link here — registration stays closed/unlinked per the `initial-rails-scaffold` decision; this screen must not imply public sign-up is available.
- Top-right of the viewport (outside the card): the **Theme Toggle** icon button (see §9) — replaces the raw "Toggle theme" text button from the current unstyled scaffold.

### Screen 6 — Sign Up
- **Root frame**: `Sign Up`, 1440×900, same centered Auth Card layout as Screen 5.
- **Auth Card contents**: wordmark → heading "Crear cuenta" (Title 1) → Email field (`mail` icon) → Password field (`lock` icon, show/hide toggle) → Confirm Password field (`lock` icon, show/hide toggle) → primary button "Crear cuenta" (full width) → single centered link back: "¿Ya tenés cuenta? Iniciar sesión".
- **Note**: designed for completeness even though the route is currently unlinked/closed (per proposal — the model stays multi-user-ready). Use when registration is reopened or accessed directly.

### Screen 7 — Forgot Password
- **Root frame**: `Forgot Password`, 1440×900, same centered Auth Card layout.
- **Auth Card contents**: wordmark → heading "¿Olvidaste tu contraseña?" (Title 1) → subtitle "Te enviaremos instrucciones para restablecerla." (Body, `secondary` color) → Email field (`mail` icon) → primary button "Enviar instrucciones" (full width) → single centered link back: "Iniciar sesión".

### Screen 8 — Reset Password
- **Root frame**: `Reset Password`, 1440×900, same centered Auth Card layout. Reached via the emailed reset link (carries a token, not user-entered — no token field shown in the UI).
- **Auth Card contents**: wordmark → heading "Restablecer contraseña" (Title 1) → New Password field (`lock` icon, show/hide toggle) → Confirm New Password field (`lock` icon, show/hide toggle) → primary button "Cambiar contraseña" (full width) → single centered link back: "Iniciar sesión".

### Screen 9 — Resend Confirmation Instructions
- **Root frame**: `Resend Confirmation`, 1440×900, same centered Auth Card layout.
- **Auth Card contents**: wordmark → heading "Reenviar instrucciones de confirmación" (Title 1) → subtitle "Te reenviaremos el email para confirmar tu cuenta." (Body, `secondary`) → Email field (`mail` icon) → primary button "Reenviar instrucciones" (full width) → secondary links, centered, stacked: "Iniciar sesión" and "¿Olvidaste tu contraseña?".

### Screen 10 — Sidebar Interaction States
- **Root frame**: `Sidebar Interaction States`, 900×0, vertical layout, padding 32 — a documentation-style frame (not a real app screen) showing the sidebar row states from §8 side by side, since a static mockup can't show hover/focus interactively.
- **Sections** (each a labeled row-group, small caption above each example):
  1. `Folder row — default` — collapsed folder row, no hover.
  2. `Folder row — hover` — same row, showing the two on-hover icons: leading `plus` ("agregar nota") + trailing `more-horizontal` (context menu), both `tertiary` color.
  3. `Folder row — creating/renaming` — the row's label replaced by an active inline text input (`inset` background, `accent` focus border, cursor caret), placeholder "Nueva carpeta".
  4. `Board row — hover` — same on-hover pattern as Folder (`plus` + `more-horizontal`), board icon leading.
  5. `Context Menu — open` — reuses the existing Context Menu popover component, anchored under a Folder row's `more-horizontal` icon, "Renombrar"/"Eliminar" options visible.
  6. `NOTAS region — at its 50% row, overflowing` — a `NOTAS` section mock (~200px tall box representing its `1fr` grid-row height when both sections are expanded) containing enough folder rows that the last one is visibly cut off at the box edge, plus a thin scroll-indicator affordance (slim `border`/`tertiary`-colored vertical bar along the right edge) — demonstrates the internal `overflow-y: auto` behavior concretely.
  7. `NOTAS region — collapsed, TABLEROS expanded` — the `NOTAS` header row only (label + `chevron-right`, rotated from the expanded `chevron-down`), no folder rows beneath it; directly below it, the `TABLEROS` region shown taller than its normal 50% split — visibly expanded to occupy the freed space, with a caption note "TABLEROS ocupa el espacio libre cuando NOTAS está colapsada (CSS Grid `:has()`, sin recálculo de alturas por JS)" to make the reflow behavior visually explicit.

### Screen 11 — Delete Confirmation Dialog (cascade variant)
- **Root frame**: `Delete Confirmation Dialog — Cascade`, 480×0, same shell as the existing Delete Confirmation Dialog (Screen from §8: warning icon, title, Cancelar/Eliminar buttons).
- Body copy example: "¿Eliminar 'Trabajo'?" title, body "Esta acción también eliminará sus 3 notas. No se puede deshacer." — demonstrates the contents-aware copy variant (vs. the existing dialog's plain leaf-item copy) so both states are documented as concrete mockups, not just spec text.

## 9. Shared auth components

### Auth Card
Centered card, max-width 420px, `surface` background, `border` 1px, 12px radius, subtle shadow (same modal treatment as Screen 4's Task Detail) — padding 32px. Vertical stack, gap 20px between field groups, gap 12px between a field's label/input/error-text trio.

**Field pattern** (Email/Password/etc.): label (Label scale, `text` color) above an input with `inset` background, `border` 1px, 8px radius, leading icon (16px, `tertiary` color) inset-left, 44-48px tall. Focus state: `border` → `accent`. Password fields add a trailing `eye`/`eye-off` icon button (toggles visibility, purely client-side).

**Validation error state** (all fields): invalid field gets `error`-colored border instead of `border`/`accent`, plus a small helper text line below the field in `error` color (Caption scale) with the specific message (e.g. "Email inválido", "La contraseña es muy corta") — replaces Devise's default unstyled red-bullet error list at the top of the form. Do not stack a separate error-summary block above the form; errors live inline, next to their field.

**Primary button**: full card width, `accent` background, `onAccent` text, 8px radius, 48px tall — same token pattern as Screen 4's "Guardar".

**Secondary links row**: Body/Caption scale, `accent` colored text, centered, no underline by default (matches the rest of the app's link styling more than the current scaffold's default blue-underlined Rails links).

### Theme Toggle (icon button)
A small ghost icon button — `sun` icon in light mode / `moon` icon in dark mode (swaps on click, matches the already-implemented Stimulus toggle behavior), 36×36px, `tertiary` icon color, `surface` background on hover, no border. Replaces the current raw "Toggle theme" text button visible in the unstyled scaffold screenshots. Position: top-right corner, 24px inset, on every screen (auth screens today; the App Shell should adopt the same treatment in a follow-up pass since it currently has no toggle placement defined).

## 6. Reusable components (name consistently across screens for future codegen)

| Component | Used in |
|---|---|
| Sidebar nav row (icon + label + optional chevron) | Screen 1 |
| Editor floating bars (formatting bar over a selection; table controls in a table; `/` command menu) | Screen 2 |
| Task card | Screens 3 |
| Column dropdown/select | Screen 4 |
| Primary/secondary button | Screen 4, Screens 5-9 |
| Context menu popover (Renombrar/Eliminar) | Screen 1 (note/board rows), Screen 3 (task cards) |
| Delete confirmation dialog | Generic — Note, Task, Board, Folder |
| Auth Card | Screens 5-9 (Log In, Sign Up, Forgot/Reset Password, Resend Confirmation) |
| Form field (label + icon input + inline error) | Screen 4, Screens 5-9 |
| Theme Toggle icon button | Screens 5-9 today; App Shell in a future pass |
| Sidebar row hover affordances (`plus`/`more-horizontal`) | Screen 1 (App Shell), documented in Screen 10 |
| Inline create/rename text input | Screen 10 — Folder/Board rows; generalizes the existing note-creation inline pattern |
| Delete Confirmation Dialog — cascade copy variant | Screen 11 |

## 7. Implementation workflow (OpenPencil MCP)

For each screen: `design_skeleton` (root + sections, with the style guide above) → `design_content` per section (using the content spec in §5/§8) → `design_refine` on the full tree. Keep each section to ~10-30 nodes per the tool's own planning guidance; the Kanban columns and the note document's blocks are already split into per-column/self-contained sections to stay under that limit.

## 8. Create / Edit / Delete patterns

Applies uniformly to **Notes** and **Tasks** (and generalizes to Boards/Folders).

### Creating
- **Folder**: a `plus` affordance next to the "NOTAS" label (ghost/dashed visual language, same as "Agregar bloque"/"Agregar columna") inserts a new folder row in-place with an active inline text input (placeholder "Nueva carpeta"). Enter confirms the name (empty → falls back to "Sin título", same convention as notes); the folder appears collapsed and empty in the list — no modal.
- **Board**: same pattern, `plus` next to "TABLEROS" — inline text input row (placeholder "Nuevo tablero"), Enter confirms (empty → "Tablero sin título"). A newly created board is seeded with the 3 starter columns (To Do / In Progress / Done) rather than zero columns — gives the user something to drop a card into immediately; all 3 remain fully rename/reorder/delete-able like any other column, per the unlimited-columns decision. Seeding, not a hard default: the user can empty the board down to zero columns if they want.
- **Note**: within an expanded Folder, a `plus` icon appears **on-hover** on the Folder's own row (leading position, before the `more-horizontal` menu icon) — clicking it creates a blank note titled "Sin título" *inside that folder* and opens it directly in the Note Editor. (Corrects the prior draft of this section, which placed note-creation at the "NOTAS" section header — notes must belong to a folder per the data model, `Folder has_many :notes`, so creation is scoped to a specific folder row, not the section as a whole.)
- **Task**: a "+ Agregar tarjeta" ghost control at the bottom of each kanban column expands into an inline single-line name input. Enter creates the card (name only, empty description) appended to that column — no modal required for the fast path.

### Editing
- **Note**: the Note Editor screen (Screen 2) IS the edit surface — no distinct "edit mode", content is directly editable inline.
- **Task**: clicking a card opens the existing Task Detail modal (Screen 4), pre-filled with its current name/description/column.
- **Folder/Board name**: "Renombrar" from the row's Context Menu (see Deleting below) turns the row's label into the same inline text input used at creation — no modal, consistent affordance for naming and renaming.

### Deleting
- Note rows, Folder rows, Board rows (sidebar) and task cards (kanban) all get a `more-horizontal` icon, visible on hover, opening a small **Context Menu** popover: "Renombrar" (icon `edit`) and "Eliminar" (icon `trash`, error-red text — destructive action styled distinctly).
- "Eliminar" opens a generic **Delete Confirmation Dialog** (reusable for Note/Task/Board/Folder): warning icon, "¿Eliminar '{name}'?" title, Cancelar (ghost) + Eliminar (destructive, error-red fill) buttons.
- **Body copy is contents-aware, not one-size-fits-all**: a leaf item (Note, Task) with nothing nested inside it uses "Esta acción no se puede deshacer." A container with children (Folder with N notes, Board with N tasks) uses "Esta acción también eliminará sus {N} notas/tareas. No se puede deshacer." — the cascade must be stated explicitly, not hidden behind a generic warning. An empty Folder/Board (0 children) uses the plain leaf-item copy.
- The Task Detail modal (Screen 4) also gets a persistent "Eliminar tarea" destructive link in its footer, far-left (`justifyContent: space_between` against the Cancelar/Guardar pair), for deleting without leaving the edit flow.
