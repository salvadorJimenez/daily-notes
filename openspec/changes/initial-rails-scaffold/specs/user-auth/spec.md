# User Auth Specification

## Purpose

Devise-backed authentication for the app: log in, log out, session persistence, and failed-login handling. Sign-up is wired end-to-end at the model/route level but not publicly reachable in this slice. The data model MUST stay multi-user-ready even though only one user exists today.

## Requirements

### Requirement: Sign-up wired but not publicly reachable

The system MUST have Devise's `registerable` module active on the `User` model and a working sign-up route/controller/view, but MUST NOT expose any UI link to sign-up, and MUST reject unauthenticated sign-up attempts reaching the route directly.

#### Scenario: Sign-up route exists but is unlinked

- GIVEN the app is running
- WHEN an unauthenticated user views any page
- THEN no link, button, or affordance to the sign-up page is rendered anywhere in the UI

#### Scenario: Direct navigation to sign-up is rejected

- GIVEN an unauthenticated user
- WHEN they navigate directly to the sign-up route (e.g. by URL)
- THEN the system MUST NOT create a new account
- AND the user is redirected away (e.g. to the login page) without completing registration

### Requirement: Log in

The system MUST allow a registered user to authenticate with valid email and password credentials via Devise's `database_authenticatable` module.

#### Scenario: Successful login with valid credentials

- GIVEN a registered user with a known email and password
- WHEN they submit the login form with correct credentials
- THEN they are authenticated
- AND they are redirected to the authenticated root route

### Requirement: Log out

The system MUST allow an authenticated user to end their session and MUST NOT allow access to authenticated pages afterward without re-authenticating.

#### Scenario: Successful logout

- GIVEN an authenticated user
- WHEN they trigger the log-out action
- THEN their session is terminated
- AND subsequent requests to authenticated routes redirect to the login page

### Requirement: Session persistence

The system MUST persist an authenticated session across page reloads and separate requests within the same browser session, using Devise's default session/cookie mechanism (with `rememberable` support for extended persistence).

#### Scenario: Session survives page reload

- GIVEN a user who just logged in successfully
- WHEN they reload the page or navigate to another authenticated route
- THEN they remain authenticated without re-entering credentials

### Requirement: Failed-login handling

The system MUST reject login attempts with invalid credentials, MUST NOT create a session, and MUST present a generic error that does not disclose whether the email or the password was wrong.

#### Scenario: Login with wrong password

- GIVEN a registered user's email
- WHEN they submit the login form with an incorrect password
- THEN authentication fails
- AND no session is created
- AND a generic "invalid email or password" message is shown

#### Scenario: Login with unregistered email

- GIVEN an email with no matching account
- WHEN a login attempt is submitted with that email
- THEN authentication fails with the same generic error as a wrong-password attempt

### Requirement: Multi-user-ready data model

The `User` model and any authorization/query code introduced in this change MUST NOT assume a single user exists. No hardcoded user reference, global singleton user lookup, or unscoped-by-design query pattern that would break under multiple users is permitted.

#### Scenario: Data model supports multiple accounts

- GIVEN the `User` model as scaffolded
- WHEN a second user record is created
- THEN both users can independently sign up (at the model level), log in, and log out without collision
- AND no application code path assumes exactly one `User` row exists
