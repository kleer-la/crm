## 1. OAuth server

- [x] 1.1 Add `doorkeeper ~> 5.9` and `fast-mcp ~> 1.6`; bundle; check `bundle-audit`
- [x] 1.2 Doorkeeper migration (public clients: nullable `secret`, `confidential` default false, PKCE columns on grants, FKs to users)
- [x] 1.3 `config/initializers/doorkeeper.rb` per design D2 (session-based `resource_owner_authenticator`, active + non-pending only, 1-day tokens, PKCE, hashed secrets, scope `mcp`)
- [x] 1.4 `SessionsController#create`: honour `session[:return_to]` (any same-site path, stored by `require_authenticated_user`); tests for open-redirect guard
- [x] 1.5 `Oauth::MetadataController` (RFC 8414 + RFC 9728) and `Oauth::RegistrationsController` (DCR, sanitised name, 20/10min); rate limit `/oauth/token` 30/min
- [x] 1.6 Tailwind consent view `doorkeeper/authorizations/new`
- [x] 1.7 `OauthAccess.authenticate` (exact scope, active user, revoke previous refresh token)
- [x] 1.8 Integration test: DCR → login → authorize → PKCE token → refresh → old refresh revoked
- [x] 1.9 Run `bin/ci`

## 2. Transport

- [x] 2.1 Port `lib/middleware/mcp_token_transport.rb` from Keventer; add `SecurityHeaders`, `RateLimit` (`RequestRateLimit` service), 500 guard from Fugazzeta
- [x] 2.2 `config/initializers/fast_mcp.rb`: server, eager-load `app/tools`, register descendants, middleware at `/mcp`
- [x] 2.3 `McpServerInstructions::TEXT` with domain invariants (design D7)
- [x] 2.4 Integration tests: initialize (+instructions), 202 notification, tools/list, tools/call, GET 405, 401 + `resource_metadata`, `invalid_token` on stale token, deactivated user 401, headers, 429, 500 guard
- [x] 2.5 Run `bin/ci`

## 3. Tool foundation

- [x] 3.1 `ApplicationTool` (current_user, `listing` envelope, unknown-arg errors, `error`, annotation defaults, schema compaction) and `AuthenticatedTool` (`requires_admin`)
- [x] 3.2 `McpWrite` service (savepoint, preview/saved, field diff) and `McpSerializer` helpers (money, dates, consultants, polymorphic links, URLs)
- [x] 3.3 `replacements` / `clear` shared schema for long text
- [x] 3.4 Test helper `McpTestHelper` (`call_tool(klass, user:, **args)`, `rpc(...)`) for Minitest
- [x] 3.5 Unit tests for base classes, McpWrite (preview leaves no rows, no activity logs)

## 4. Read tools

- [x] 4.1 `users` (assignable consultants)
- [x] 4.2 `search` (prospects, customers, contacts, proposals; reuse pg_search scopes)
- [x] 4.3 `pipeline` (value, open by status, stale, pending conversion, unclaimed inbound, overdue tasks; filter by consultant)
- [x] 4.4 Tests for each, incl. truncation envelope
- [x] 4.5 Run `bin/ci`

## 5. Entity tools

- [x] 5.1 `prospects` list/get/create/update/disqualify/convert (reuse `ConvertProspectService`; converted = read-only)
- [x] 5.2 `customers` list/get/create/update
- [x] 5.3 `contacts` list/create/update/delete
- [x] 5.4 `proposals` list/get/create/update/mark_won/mark_lost/mark_no_response/claim/delete(draft only)
- [x] 5.5 `tasks` list/get/create/update/mark_done/cancel/reassign/delete
- [x] 5.6 `activity` list/log_touchpoint (with `occurred_at`)
- [x] 5.7 Tests per tool: happy path, preview vs confirm, validation errors, domain-rule refusals, unknown operation
- [x] 5.8 Test: total `tools/list` payload stays under a budget (e.g. 40 KB)
- [x] 5.9 Run `bin/ci`

## 6. Suggestions and connections

- [x] 6.1 `McpSuggestion` model + migration (status, author, resolved_by, resolved_at, `triage!`)
- [x] 6.2 `suggest_mcp_improvement` and `mcp_suggestions` (admin) tools
- [x] 6.3 `/admin/mcp_suggestions` triage page
- [x] 6.4 `/admin/mcp_connections`: own connections for everyone, all for admins; revoke all tokens of client+user
- [x] 6.5 `oauth_clients` tool (admin; list / revoke with preview)
- [x] 6.6 Tests (model, tools, controllers incl. authorization)
- [x] 6.7 Run `bin/ci`

## 7. Docs and rollout

- [x] 7.1 `docs/mcp.md` (connect from claude.ai / Desktop / Claude Code, conventions, revoking, "reconnect after deploying new tools")
- [x] 7.2 CONTEXT.md: "MCP connection" entry; AGENTS.md: MCP conventions summary (entity+operation, confirm, instructions hold invariants)
- [x] 7.3 Deploy; connect from claude.ai; smoke test read + preview + confirmed write (deployed 8c50040 on 2026-12-11; read confirmed from claude.ai; write path covered by tests)

## 8. Found along the way

- [x] 8.1 Persistent sign-in: `config/initializers/session_store.rb` (`expire_after: 30.days`, sliding). The session cookie had no expiry and died with the browser.
- [x] 8.2 Primary-contact and last-contact rules moved from `ContactsController` to `Contact` (`after_save`, `remove!`) so the web and MCP share them.
- [x] 8.3 `addressable` 2.9.2 → 2.10.0 (bundler-audit was already failing on main).
