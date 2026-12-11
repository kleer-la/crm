## Why

The team already works with Claude against Keventer and Fugazzeta through remote MCP connectors. The CRM has no such surface: answering "what's stale in my pipeline?", logging a call after a meeting, or creating a follow-up task means opening the web UI. A remote MCP server lets consultants read and operate the CRM from claude.ai, Claude Desktop and Claude Code, with the same login, the same permissions and the same conventions they already know from the other two connectors.

## What Changes

- Add a remote MCP server at `POST /mcp` (Streamable HTTP, stateless) built on `fast-mcp`, with the transport ported from Keventer plus Fugazzeta's hardening (security headers, rate limit, 500 guard).
- Add an OAuth 2.1 authorization server with Doorkeeper: dynamic client registration, PKCE (S256 only), refresh tokens, `.well-known` metadata (RFC 8414 + RFC 9728). The resource owner is the CRM `User` already signed in with Google; pending or deactivated users cannot authorize nor use a token.
- Add tools in Keventer's **one tool per entity + `operation`** style:
  - `prospects` — list / get / create / update / disqualify / convert
  - `customers` — list / get / create / update
  - `contacts` — list / create / update / delete
  - `proposals` — list / get / create / update / mark_won / mark_lost / mark_no_response / claim / delete (drafts only)
  - `tasks` — list / get / create / update / mark_done / cancel / reassign / delete
  - `activity` — list (timeline of a record) / log_touchpoint
  - `pipeline` — read-only summary: pipeline value, open proposals by status, stale proposals, pending conversions, unclaimed inbound leads, overdue tasks
  - `search` — cross-entity search (prospects, customers, contacts, proposals)
  - `users` — list assignable consultants (to resolve names → ids)
  - `suggest_mcp_improvement` / `mcp_suggestions` — feedback loop, same contract as the other apps
  - `oauth_clients` — admin only: list / revoke connected clients
- Every write follows the **confirm two-step**: `confirm=false` (default) returns a preview with the diff and validation errors, nothing saved; `confirm=true` saves.
- Server `instructions` carry the CRM's domain invariants (conversion is one-way, proposals are never deleted once sent, ActivityLog is append-only, intake leads must be claimed, etc.) plus the suggestion nudge.
- Admin UI: "MCP connections" page (each user sees and revokes their own; admins see all) and an MCP suggestions triage page.

Non-goals (deferred):

- Conversations / outbound messaging (WhatsApp, Instagram) through MCP — sending to customers is outward-facing and deserves its own change.
- CSV imports, user management, canned responses, settings via MCP.
- Personal access tokens / global API keys (Fugazzeta's legacy surface). OAuth only.
- MCP resources and prompts; only tools.

## Capabilities

### New Capabilities

- `mcp-server`: Remote MCP endpoint with OAuth 2.1 authorization, exposing CRM read and write operations to Claude clients under the same role rules as the web UI.

### Modified Capabilities

- `google-auth`: login returns to the page that asked for it (so the OAuth authorize flow resumes after Google sign-in; today `SessionsController#create` always redirects to root), and the session persists 30 days instead of dying with the browser.

## Impact

- **Gems**: `fast-mcp` (~> 1.6), `doorkeeper` (~> 5.9).
- **DB**: Doorkeeper tables (`oauth_applications`, `oauth_access_grants`, `oauth_access_tokens`), `mcp_suggestions`.
- **New code**: `config/initializers/{fast_mcp,doorkeeper}.rb`, `lib/middleware/mcp_token_transport.rb`, `app/controllers/oauth/{metadata,registrations}_controller.rb`, `app/tools/*`, `app/services/{oauth_access,mcp_server_instructions,mcp_write,request_rate_limit}.rb`, admin pages for connections and suggestions.
- **Modified code**: `SessionsController` (return-to), routes, `config/ci.rb` unaffected.
- **Ops**: production must serve `/.well-known/*` and `/mcp` through Kamal proxy as-is (no auth in front). Clients cache tool lists: reconnect the connector after deploying new tools.
- **Docs**: `docs/mcp.md` (how to connect, conventions), CONTEXT.md entry for "MCP connection".
