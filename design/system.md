# Design system (synced from the project)

Sources: `app/assets/stylesheets/theme.css` (tokens), `app/assets/stylesheets/board_view.css` (board values).

## Colors

| Token | Light | Dark | Usage |
| --- | --- | --- | --- |
| `--color-background` | `#F5F7FA` | `#0F172A` | page |
| `--color-surface` | `#FFFFFF` | `#1E293B` | cards, sidebar, dialogs |
| `--color-inset` | `#EDF0F4` | `#26344A` | counters, hover, wells |
| `--color-text` | `#1E293B` | `#F1F5F9` | main text |
| `--color-secondary` | `#475569` | `#CBD5E1` | secondary text |
| `--color-tertiary` | `#94A3B8` | `#64748B` | icons, visible borders |
| `--color-muted` | `#CBD5E1` | `#475569` | quiet fills |
| `--color-accent` | `#64748B` | `#94A3B8` | accent |
| `--color-accent-hover` | `#475569` | `#CBD5E1` | accent hover |
| `--color-on-accent` | `#FFFFFF` | `#0F172A` | text on accent |
| `--color-border` | `#E2E8F0` | `#334155` | borders |
| `--color-success` | `#22C55E` | `#4ADE80` | success |
| `--color-success-strong` | `#15803D` | `#15803D` | success fill with white text |
| `--color-warning` | `#EAB308` | `#FACC15` | warning |
| `--color-error` | `#EF4444` | `#F87171` | error |
| `--color-error-strong` | `#B91C1C` | `#B91C1C` | danger fill and light-theme error text |

## Typography

| Token | Value |
| --- | --- |
| `--font-family-base` | `'Atkinson Hyperlegible', system-ui, sans-serif` |

Sizes (board): title 2rem/700, column name and card name 0.875rem/700, description and counter 0.75rem.

## Spacing

4, 8, 12, 16, 24, 32 px (`board_view.css`). Board padding 32px, column gap 24px, column width 250-360px.

## Radius

6px buttons, 8px ghost controls, 12px cards and dialogs, 999px counters.

## Shadows

Card: `0 1px 2px rgb(0 0 0 / 4%)`.

## Motion

The sources define no motion tokens. Proposed for the boards redesign: 150ms `cubic-bezier(.2,.8,.2,1)` for drag reflow and drop; none under `prefers-reduced-motion`.

## Component rules

- Secondary text uses `--color-secondary` (AA in both themes), never `--color-tertiary`.
- Done cards are quieted with opacity, not low-contrast text.

## Proposed (not in the project yet)

Label colors for the boards redesign, always shown with their text: red, amber, green, blue, violet, gray.
