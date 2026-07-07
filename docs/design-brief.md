# Design Brief — Notes & Boards (Rails app)

## 1. Product overview

A personal productivity webapp built primarily in Rails (Hotwire: Stimulus + Turbo Streams + SortableJS), combining:

- A **Notion-style block-based note editor** — notes organized in flat folders, each note built from reorderable blocks (paragraph, heading, checklist, bulleted list, table).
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
│   └── Blocks: paragraph | heading | checklist | bulleted-list | table
└── Board View (main panel when a board is selected)
    └── Columns: To Do | In Progress | Done → Task cards
        └── Task Detail (modal, on card click)
```

## 5. Screens (one `design_skeleton` call each)

### Screen 1 — App Shell (Sidebar)
- **Root frame**: `App Shell`, 1440×900, horizontal layout.
- **Sections**:
  1. `Sidebar` — vertical, ~260px, surface background, right border. Contains:
     - App/workspace name at top
     - "NOTAS" overline label + list of folder rows (icon `folder` + name + chevron); one folder expanded showing 2 nested note rows (icon `sticky-note`, indented)
     - "TABLEROS" overline label + list of board rows (icon `square-kanban` + name)
     - Bottom: user row (icon `circle-user-round` + name), pinned to bottom
  2. `Main Panel (placeholder)` — fill remaining width, empty/neutral background, can reuse Screen 2's content when composing the real app, but for this frame keep it a simple placeholder panel with a centered "Select a note or board" empty state.

### Screen 2 — Note Editor
- **Root frame**: `Note Editor`, 900×0 (auto-height), vertical layout, padding 32/36.
- **Sections**:
  1. `Header` — note title as large bold text (Title 1/Display scale), editable-looking (no visible input chrome, just large text).
  2. `Blocks` — vertical stack, gap 4-8px between blocks, each block row = `grip-vertical` drag-handle icon (left, muted color, 16px) + block content:
     - Paragraph block: body-sized placeholder text (2-3 lines)
     - Heading block: bold, larger text (Title 2 scale)
     - Checklist block: 3 rows, each with a checkbox icon (`square` unchecked / `square-check-big` checked — 1 checked, 2 unchecked) + label text (checked item uses strikethrough + muted color)
     - Bulleted list block: 3 items, each with a bullet dot + text
     - Table block: 3 columns × 2 rows, inset-surface cell backgrounds, thin borders, plain text per cell
  3. `Add Block Affordance` — subtle row with `plus` icon (16px, tertiary color) + "Agregar bloque" text, low-contrast/ghost styling.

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

## 6. Reusable components (name consistently across screens for future codegen)

| Component | Used in |
|---|---|
| Sidebar nav row (icon + label + optional chevron) | Screen 1 |
| Block row (drag handle + content) | Screen 2 |
| Task card | Screens 3 |
| Column dropdown/select | Screen 4 |
| Primary/secondary button | Screen 4 |
| Context menu popover (Renombrar/Eliminar) | Screen 1 (note/board rows), Screen 3 (task cards) |
| Delete confirmation dialog | Generic — Note, Task, Board, Folder |

## 7. Implementation workflow (OpenPencil MCP)

For each screen: `design_skeleton` (root + sections, with the style guide above) → `design_content` per section (using the content spec in §5/§8) → `design_refine` on the full tree. Keep each section to ~10-30 nodes per the tool's own planning guidance; the Kanban columns and Note blocks are already split into per-column/self-contained sections to stay under that limit.

## 8. Create / Edit / Delete patterns

Applies uniformly to **Notes** and **Tasks** (and generalizes to Boards/Folders).

### Creating
- **Note**: a `plus` affordance next to the "NOTAS" label (same ghost/dashed visual language as "Agregar bloque"/"Agregar columna") creates a blank note titled "Sin título" and opens it directly in the Note Editor — no separate modal, matches Notion.
- **Task**: a "+ Agregar tarjeta" ghost control at the bottom of each kanban column expands into an inline single-line name input. Enter creates the card (name only, empty description) appended to that column — no modal required for the fast path.

### Editing
- **Note**: the Note Editor screen (Screen 2) IS the edit surface — no distinct "edit mode", content is directly editable inline.
- **Task**: clicking a card opens the existing Task Detail modal (Screen 4), pre-filled with its current name/description/column.

### Deleting
- Note rows (sidebar) and task cards (kanban) get a `more-horizontal` icon, visible on hover, opening a small **Context Menu** popover: "Renombrar" (icon `edit`) and "Eliminar" (icon `trash`, error-red text — destructive action styled distinctly).
- "Eliminar" opens a generic **Delete Confirmation Dialog** (reusable for Note/Task/Board/Folder): warning icon, "¿Eliminar '{name}'?" title, "Esta acción no se puede deshacer." body copy, Cancelar (ghost) + Eliminar (destructive, error-red fill) buttons.
- The Task Detail modal (Screen 4) also gets a persistent "Eliminar tarea" destructive link in its footer, far-left (`justifyContent: space_between` against the Cancelar/Guardar pair), for deleting without leaving the edit flow.
