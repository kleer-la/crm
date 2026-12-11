## ADDED Requirements

### Requirement: Login resumes the requested page
When a signed-out user requests a page with GET (including the MCP OAuth authorize endpoint) and is sent to login, the system SHALL remember that path and, after a successful Google sign-in of an active consultant or admin, SHALL redirect back to it instead of the dashboard. Only same-site paths (starting with `/`, not `//`) SHALL be remembered.

#### Scenario: Return to consent after sign-in
- **WHEN** a signed-out user opens `/oauth/authorize?...`, is redirected to login and signs in with Google
- **THEN** they are redirected to the same `/oauth/authorize?...` URL

#### Scenario: No open redirect
- **WHEN** the requested path is protocol-relative (`//host/...`)
- **THEN** it is ignored and the user lands on the dashboard

### Requirement: Sign-in persists across browser restarts
The session cookie SHALL carry an expiry of 30 days, renewed on every request, so a user stays signed in after closing the browser until 30 days without use, sign-out or deactivation.

#### Scenario: Cookie has an expiry
- **WHEN** a user signs in
- **THEN** the session cookie is set with an `expires` attribute
