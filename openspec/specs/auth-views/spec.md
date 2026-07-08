# Auth Views Specification

## Purpose

Defines the styled presentation layer for the 5 Devise auth screens (Log In, Sign Up, Forgot Password, Reset Password, Resend Confirmation), rendered as a shared Auth Card per design-brief §5/§9. View-layer only — reuses existing `user-auth` behavior and `theming` tokens unchanged.

## Requirements

### Requirement: Auth Card Screen Rendering

Each of the 5 auth screens MUST render the shared Auth Card component with the exact fields, verbatim Spanish copy, and layout order specified in design-brief §5.

#### Scenario: Log In renders correct fields

- GIVEN a visitor navigates to the login screen
- THEN the Auth Card shows heading "Iniciar sesión", Email field, Password field, a "Recordarme" checkbox, primary button "Iniciar sesión", and links "¿Olvidaste tu contraseña?" / "¿No recibiste las instrucciones de confirmación?"
- AND no "Crear cuenta" link is present

#### Scenario: Sign Up renders correct fields

- GIVEN a visitor navigates directly to the sign-up path
- THEN the Auth Card shows heading "Crear cuenta", Email, Password, Confirm Password fields, primary button "Crear cuenta", and link "¿Ya tenés cuenta? Iniciar sesión"

#### Scenario: Forgot Password renders correct fields

- GIVEN a visitor navigates to the forgot-password screen
- THEN the Auth Card shows heading "¿Olvidaste tu contraseña?", subtitle "Te enviaremos instrucciones para restablecerla.", Email field only, primary button "Enviar instrucciones", and link "Iniciar sesión"

#### Scenario: Reset Password renders correct fields

- GIVEN a visitor follows a valid password-reset link
- THEN the Auth Card shows heading "Restablecer contraseña", New Password and Confirm New Password fields, primary button "Cambiar contraseña", and link "Iniciar sesión"

#### Scenario: Resend Confirmation renders correct fields

- GIVEN a visitor navigates to the resend-confirmation screen
- THEN the Auth Card shows heading "Reenviar instrucciones de confirmación", subtitle "Te reenviaremos el email para confirmar tu cuenta.", Email field only, primary button "Reenviar instrucciones", and links "Iniciar sesión" / "¿Olvidaste tu contraseña?"

### Requirement: Inline Per-Field Validation Errors

The system MUST render field-level validation errors inline, next to each invalid field, instead of Devise's default top error-summary list. Invalid fields MUST carry `aria-invalid="true"` and `aria-describedby` referencing the id of their inline error text.

#### Scenario: Invalid submission shows inline error

- GIVEN a user submits an auth form with an invalid field (e.g. malformed email)
- THEN the field's input has `aria-invalid="true"` and `aria-describedby` pointing to an error element with the specific message
- AND no top-of-form error-summary block is rendered

#### Scenario: Valid resubmission clears the error

- GIVEN a field previously showed an inline error
- WHEN the user corrects the value and resubmits successfully
- THEN the field no longer has `aria-invalid` set and its inline error text is absent

### Requirement: Password Visibility Toggle

Every password-type field MUST provide a trailing show/hide icon button (`eye`/`eye-off`) that toggles the input's visibility client-side without a page reload.

#### Scenario: Toggling visibility

- GIVEN a password field is masked (type="password")
- WHEN the user clicks the trailing visibility icon
- THEN the field's value becomes visible (type="text") and the icon swaps to `eye-off`
- AND clicking again re-masks the field and restores the `eye` icon

### Requirement: Theme Toggle Presentation

The theme toggle MUST be rendered as a 36×36px icon button (`sun` in light mode, `moon` in dark mode) positioned top-right on every auth screen, preserving its existing toggle behavior — only presentation changes from the prior text button.

#### Scenario: Icon reflects and toggles active theme

- GIVEN an auth screen is rendered in light mode
- THEN the theme toggle shows the `sun` icon
- WHEN the user clicks the toggle
- THEN the theme switches to dark, the icon becomes `moon`, and the choice persists as before (unchanged mechanism)

### Requirement: Flash Message Styling

Flash messages (notice/alert) rendered on auth screens MUST use styling consistent with the Auth Card visual language; underlying flash behavior (when they appear, their content) MUST remain unchanged.

#### Scenario: Flash renders in Auth Card styling

- GIVEN an auth action sets a flash notice (e.g. "email de confirmación reenviado")
- WHEN the resulting screen renders
- THEN the flash appears styled consistently with the Auth Card (tokens, radius, spacing) rather than an unstyled default

### Requirement: Theme Token Fidelity

Each of the 5 auth screens MUST render correctly in both light and dark themes using only existing `--color-*` tokens and `data-theme`; no new tokens may be introduced.

#### Scenario: Screen renders under both themes

- GIVEN an auth screen is loaded with `data-theme="light"`
- THEN all Auth Card elements use existing light-mode token values
- WHEN `data-theme` is `dark`
- THEN the same elements resolve to existing dark-mode token values with no unstyled/hardcoded-color regions

### Requirement: Sign-Up Route Stays Unreachable

None of the 5 auth screens MUST contain a link to the sign-up path. Registration-closed behavior is unchanged by this restyle.

#### Scenario: No sign-up link exposed

- GIVEN any of the Log In, Forgot Password, Reset Password, or Resend Confirmation screens
- THEN no link or button targets the sign-up route
- AND directly visiting the sign-up path still renders the styled Sign Up Auth Card without altering the existing registration-closed guard
