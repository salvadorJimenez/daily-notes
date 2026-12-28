# Theming Specification

## Purpose

Token-based light/dark theming via CSS custom properties, defaulting to the OS `prefers-color-scheme`, with a manual override persisted in a cookie so the correct theme renders server-side on first paint (no flash of unstyled/wrong theme).

## Requirements

### Requirement: Default theme follows system preference

When no theme cookie is present, the system MUST render using the visitor's `prefers-color-scheme` (`light` or `dark`) as the default theme.

#### Scenario: First visit with no cookie, OS in dark mode

- GIVEN a visitor with no `theme` cookie set and OS preference `prefers-color-scheme: dark`
- WHEN they load any page
- THEN the page renders with the dark token values applied

#### Scenario: First visit with no cookie, OS in light mode

- GIVEN a visitor with no `theme` cookie set and OS preference `prefers-color-scheme: light`
- WHEN they load any page
- THEN the page renders with the light token values applied

### Requirement: Manual toggle persists in a cookie

The system MUST let a user manually toggle the theme, and MUST persist that choice in a cookie named `theme` with allowed values `light` or `dark`, a 1-year expiry, and `SameSite=Lax`. The manual choice MUST override `prefers-color-scheme` on subsequent visits.

#### Scenario: Toggling theme sets the cookie

- GIVEN a page is loaded in the light theme
- WHEN the user activates the theme toggle
- THEN a `theme=dark` cookie is set with `SameSite=Lax` and ~1-year expiry
- AND the page immediately reflects the dark token values

#### Scenario: Cookie choice overrides OS preference on return visit

- GIVEN a `theme=light` cookie is set
- AND the OS preference is `prefers-color-scheme: dark`
- WHEN the user loads any page
- THEN the light theme is rendered, not the OS-preferred dark theme

### Requirement: Server renders correct theme on first paint (no FOUC)

The system MUST determine the theme class server-side (from the `theme` cookie, falling back to a server-readable default when absent) and include it in the initial HTML response. The system MUST NOT rely solely on client-side JavaScript or `localStorage` to apply the theme after page load.

#### Scenario: No flash of wrong theme on reload

- GIVEN a `theme=dark` cookie is set
- WHEN the user reloads the page
- THEN the initial HTML response already contains the dark theme class on the root element
- AND no visible flash of the light theme occurs before dark styles apply

### Requirement: Card label color tokens in both themes

The system MUST define a text and a fill custom property for each of the six card label colors (`--color-label-<color>` and `--color-label-<color>-bg`), with exactly these light/dark values. Label text on its fill MUST keep WCAG AA contrast (4.5:1) in both themes, including on a faded Done card.

| Color | Light text / fill | Dark text / fill |
|---|---|---|
| `red` | `#991B1B` / `#FEE2E2` | `#FECACA` / `#4C1D24` |
| `amber` | `#7A460C` / `#FEF3C7` | `#FDE68A` / `#453411` |
| `green` | `#166534` / `#DCFCE7` | `#BBF7D0` / `#14391F` |
| `blue` | `#1E40AF` / `#DBEAFE` | `#BFDBFE` / `#172F54` |
| `violet` | `#5B21B6` / `#EDE9FE` | `#DDD6FE` / `#32255C` |
| `gray` | `#334155` / `#E2E8F0` | `#E2E8F0` / `#334155` |

#### Scenario: Label pills stay readable

- GIVEN a card with a label of any of the six colors
- WHEN it is shown in the light or the dark theme
- THEN the label's name has at least 4.5:1 contrast against its fill

### Requirement: All 14 color tokens defined for light and dark

The system MUST define CSS custom properties for all 14 tokens below, with exactly these light/dark values, applied consistently across `:root` (light) and the dark theme selector.

| Token | Light | Dark |
|---|---|---|
| `background` | `#F5F7FA` | `#0F172A` |
| `surface` | `#FFFFFF` | `#1E293B` |
| `inset` | `#EDF0F4` | `#26344A` |
| `text` | `#1E293B` | `#F1F5F9` |
| `secondary` | `#475569` | `#CBD5E1` |
| `tertiary` | `#94A3B8` | `#64748B` |
| `muted` | `#CBD5E1` | `#475569` |
| `accent` | `#64748B` | `#94A3B8` |
| `accentHover` | `#475569` | `#CBD5E1` |
| `onAccent` | `#FFFFFF` | `#0F172A` |
| `border` | `#E2E8F0` | `#334155` |
| `success` | `#22C55E` | `#4ADE80` |
| `warning` | `#EAB308` | `#FACC15` |
| `error` | `#EF4444` | `#F87171` |

#### Scenario: All tokens present in both themes

- GIVEN the compiled stylesheet
- WHEN the light theme scope and the dark theme scope are each inspected
- THEN all 14 tokens above are defined in both, with the exact hex values from the table

#### Scenario: `onAccent` inverts correctly against brightened accent/error

- GIVEN dark mode is active, where `accent` (`#94A3B8`) and `error` (`#F87171`) are both lightened relative to their light-mode values for contrast against the dark background
- WHEN text or an icon is rendered on top of an accent- or error-filled button
- THEN it uses the `onAccent` token, which resolves to `#0F172A` (near-black) in dark mode — not the light-mode `#FFFFFF`
- AND contrast between the button fill and the `onAccent` foreground remains adequate in both light and dark themes
