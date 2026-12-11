## Purpose
Expose CRM data and capabilities to Claude through a remote MCP server at `/mcp`, authenticated with OAuth 2.1, with confirmed two-step writes that reuse the same business rules as the web app.

## Requirements

### Requirement: Streamable HTTP MCP endpoint
The system SHALL expose a stateless MCP endpoint at `POST /mcp` that accepts a JSON-RPC message and answers with `application/json`. A request yields `200` with the response; a notification yields `202` with an empty body. `GET /mcp` SHALL answer `405`, `DELETE /mcp` SHALL answer `200`. Responses SHALL carry `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy: no-referrer` and `Cache-Control: no-store`.

#### Scenario: Initialize returns server instructions
- **WHEN** an authenticated client posts an `initialize` request
- **THEN** the response includes `serverInfo` and an `instructions` string containing the CRM domain rules

#### Scenario: Notification is acknowledged
- **WHEN** an authenticated client posts `notifications/initialized`
- **THEN** the system responds `202` with no body

#### Scenario: Unexpected error does not leak details
- **WHEN** a tool raises an unhandled exception
- **THEN** the system responds with a JSON-RPC error code `-32603` and a generic message, and logs the exception

#### Scenario: Rate limit
- **WHEN** a single IP exceeds 300 MCP requests in one minute
- **THEN** the system responds `429` with a JSON-RPC error

### Requirement: OAuth 2.1 authorization
The system SHALL act as an OAuth 2.1 authorization server for the MCP resource: authorization code with PKCE (S256 only), refresh tokens, dynamic client registration at `POST /oauth/register` for public clients, and metadata at `/.well-known/oauth-authorization-server` and `/.well-known/oauth-protected-resource`. The resource owner SHALL be the CRM user signed in with Google, and a consent screen SHALL always be shown. Only active users with role consultant or admin SHALL be able to authorize or use a token. Access tokens SHALL expire after 1 day; using a refreshed token SHALL revoke the previous refresh token.

#### Scenario: Unauthenticated request is challenged
- **WHEN** a request reaches `/mcp` without a Bearer token
- **THEN** the system responds `401` with `WWW-Authenticate: Bearer resource_metadata="<base>/.well-known/oauth-protected-resource"`

#### Scenario: Stale token asks for refresh
- **WHEN** a request carries an expired or revoked Bearer token
- **THEN** the `401` `WWW-Authenticate` header also includes `error="invalid_token"`

#### Scenario: Authorize resumes after Google login
- **WHEN** a signed-out user opens the authorize URL, signs in with Google, and is an active consultant
- **THEN** they land back on the consent screen for that client

#### Scenario: Pending or deactivated user
- **WHEN** a pending or deactivated user tries to authorize, or presents a token issued before deactivation
- **THEN** authorization is refused, and the token is answered with `401`

#### Scenario: Client registration is sanitised and rate limited
- **WHEN** a client registers with a `client_name` containing control characters or longer than 60 characters
- **THEN** the stored name is cleaned and truncated; and more than 20 registrations from one IP in 10 minutes are rejected with `429`

### Requirement: Entity tools with operations
The system SHALL expose tools named `prospects`, `customers`, `contacts`, `proposals`, `tasks`, `activity`, `pipeline`, `search`, `users`, `suggest_mcp_improvement`, `mcp_suggestions` and `oauth_clients`. Each multi-operation tool SHALL take an `operation` argument and SHALL answer an unknown operation or unknown argument with an error listing the valid ones. Tools SHALL declare MCP annotations: read-only tools `readOnlyHint: true`; tools able to delete `destructiveHint: true`. Business rules SHALL be the same as in the web UI, enforced by reusing the existing models and services.

#### Scenario: Unknown operation
- **WHEN** a client calls `prospects` with `operation: "archive"`
- **THEN** the result is `{status: "error"}` naming the valid operations

#### Scenario: Converted prospect is read-only
- **WHEN** a client calls `prospects operation=update` on a converted prospect
- **THEN** the result is an error pointing to the resulting customer

#### Scenario: Sent proposal cannot be deleted
- **WHEN** a client calls `proposals operation=delete` on a proposal that is not a draft
- **THEN** the result is an error suggesting to close it as won, lost or no_response

#### Scenario: Claiming an inbound lead
- **WHEN** a consultant calls `proposals operation=claim confirm=true` on an open proposal owned by the Intake user
- **THEN** the consultant becomes responsible for the proposal and, if still owned by Intake, its prospect

#### Scenario: Admin-only tool
- **WHEN** a consultant (not admin) calls `oauth_clients` or `mcp_suggestions` with a triage operation
- **THEN** the call is refused as unauthorized

### Requirement: Confirmed writes
Every operation that changes data SHALL accept `confirm` (default `false`). Without confirmation the system SHALL validate the change and return `{status: "preview", changes, warnings, errors}` with nothing persisted and no activity log entries. With `confirm: true` it SHALL persist and return `{status: "saved"}` with the record and its web URL. Writes SHALL be attributed to the token's user in the activity log where the model records a user.

#### Scenario: Preview leaves no trace
- **WHEN** a client calls `tasks operation=create` with valid data and no `confirm`
- **THEN** the response shows the task to be created and no Task or ActivityLog row exists afterwards

#### Scenario: Invalid write
- **WHEN** a client calls `proposals operation=mark_won confirm=true` without `win_loss_reason`
- **THEN** the result is `{status: "error"}` with the validation messages and nothing is saved

#### Scenario: Touchpoint attributed to the user
- **WHEN** a consultant calls `activity operation=log_touchpoint confirm=true` on a customer
- **THEN** an ActivityLog touchpoint is created with that consultant as user and the customer's last activity date is updated

### Requirement: Listings never truncate silently
List operations SHALL default to 25 items and accept `limit` up to 100. Responses SHALL include `returned`, `total`, `truncated` and, when truncated, a `note` naming the filters available to narrow the result.

#### Scenario: Truncated listing
- **WHEN** 40 open proposals exist and a client lists proposals without limit
- **THEN** the response has `returned: 25`, `total: 40`, `truncated: true` and a note mentioning status, consultant and search filters

### Requirement: MCP improvement suggestions
The system SHALL let any MCP user record friction with `suggest_mcp_improvement` (`friction` required; `goal`, `proposal`, `tools` optional), stored with its author and status `pending`. Admins SHALL list and triage suggestions (`tracked`, `done`, `dismissed`, back to `pending`) through `mcp_suggestions` and an admin page; triaging to a non-pending status SHALL require a resolution and record who resolved it and when.

#### Scenario: Recording a suggestion
- **WHEN** a consultant calls `suggest_mcp_improvement` with a friction text
- **THEN** a pending suggestion is stored with that consultant as author and its id is returned

### Requirement: MCP connection management
Users SHALL see their own MCP connections (client name, created, last used) at an admin-area page and revoke them; admins SHALL see all users' connections. Revoking SHALL revoke every access and refresh token of that client for that user. Admins SHALL also list and revoke OAuth clients via the `oauth_clients` tool, with preview before revoking.

#### Scenario: Revoking a connection
- **WHEN** a user revokes their claude.ai connection
- **THEN** the next MCP request with any of that client's tokens for that user gets `401`, and a refresh attempt fails

### Requirement: Read-only Instagram conversations
The `conversations` tool SHALL let any consultant list Instagram conversations (filtered by status, contact name, linked prospect or customer, and assignee) and read their messages oldest first with paging. It SHALL NOT expose conversations of other platforms, SHALL NOT send messages, and reading SHALL NOT mark a conversation as read.

#### Scenario: Reading an Instagram conversation
- **WHEN** Claude calls `conversations` operation=get with an Instagram conversation id
- **THEN** it receives the conversation and its last messages, with who sent each one

#### Scenario: Other platforms are hidden
- **WHEN** Claude asks for a WhatsApp conversation by id
- **THEN** the answer is "No conversation with id …"
