## Context

Keventer (`~/projects/eventer`) and Fugazzeta (`~/projects/fugazzeta`) already run remote MCP servers that the team uses daily from claude.ai. Both share one architecture: `fast-mcp` 1.6 tools, a custom Rack transport adding stateless Streamable HTTP, and a Doorkeeper OAuth 2.1 server with DCR. They diverged on tool granularity and hardening. This change ports that architecture to the CRM, taking from each what is more mature, so the three connectors feel the same to the user and the same to whoever maintains them.

The CRM differs from both in two ways that shape the port:

- **Auth is plain session + Google OmniAuth** (no Devise, no ActiveAdmin). Closest to Fugazzeta's `session[:user_id]` model; no Warden ordering concern.
- **Tests are Minitest + FactoryBot**, not RSpec. Spec files from K/F are translated, not copied.
- **Permissions are flat**: any active consultant or admin can do everything on business records; only `oauth_clients` and `mcp_suggestions` triage are admin-only. No CanCanCan needed — a tiny `admin?` check.

## Goals / Non-Goals

**Goals:** same connector experience as Keventer/Fugazzeta; every UI-level business rule enforced identically through MCP (reuse models/services, never re-implement); safe writes (preview first); token-efficient outputs.

**Non-Goals:** messaging, admin features beyond OAuth clients and suggestions, PATs, MCP resources/prompts, per-call audit table.

## Decisions

### D1. `fast-mcp` + custom transport (ported from Keventer, hardened as Fugazzeta)
Use `fast-mcp ~> 1.6` and port `lib/middleware/mcp_token_transport.rb` from Keventer (stateless `POST /mcp`, captures the response via `Thread.current`, injects `instructions` into `initialize`, `GET` → 405, `DELETE` → 200). Prepend Fugazzeta's `SecurityHeaders`, `RateLimit` (300/min per IP, via `Rails.cache`) and the `rescue StandardError` → JSON-RPC `-32603` without leaking the message.
*Alternative*: official `mcp` Ruby SDK. Rejected for now: diverging from the two siblings costs more than it buys; migrate the three together if ever.

### D2. Doorkeeper OAuth 2.1, Keventer's token semantics
Config as in both siblings: `authorization_code` + `refresh_token`, `force_pkce`, `hash_token_secrets`, `hash_application_secrets`, `default_scopes :mcp`, `enforce_configured_scopes`, consent screen always shown, access token 1 day (Keventer #242, avoids hourly re-auth).
- `base_controller "ApplicationController"`: the consent screen gets the app layout and the existing login / active-role filters (signed-out → login, pending → pending page, deactivated → logout). `resource_owner_authenticator` is then just `current_user`.
- `require_authenticated_user` stores the requested GET path in `session[:return_to]` (same-site paths only: starts with `/`, not `//`), and `SessionsController#create` goes back to it. This is general — any deep link survives the login — not only the authorize URL.
- `OauthAccess.authenticate(bearer)` from Keventer: exact scope `mcp`, `accessible?`, user active and not pending, and `revoke_previous_refresh_token!` on valid use.
- 401 carries `WWW-Authenticate: Bearer resource_metadata="…/.well-known/oauth-protected-resource"`, plus `error="invalid_token"` when a stale token was presented (so clients refresh instead of re-login).
- DCR (`POST /oauth/register`) rate-limited 20/10 min, public clients only, `client_name` sanitised (Fugazzeta).
- `/oauth/token` rate-limited 30/min (Fugazzeta).
- Consent screen: custom Tailwind view matching the login page (client name, "will access the CRM as <user>").

### D3. Tools: one per entity with `operation` (Keventer style)
claude.ai lists each tool as a separate permission toggle; ~11 tools instead of ~45. Each tool has `OPERATIONS = %w[…]`, dispatches with `case`, and an unknown operation lists the valid ones. Argument descriptions say which operation they apply to ("create/update: …").
Base classes:
- `ApplicationTool < ActionTool::Base` — `current_user` from bearer, `listing` envelope, unknown-argument friendly errors (Keventer), `error(msg)`, annotation defaults and schema compaction (Fugazzeta).
- `AuthenticatedTool < ApplicationTool` — `authorize { current_user.present? }`; `requires_admin` helper.
Mixed read/write tools set `read_only_hint: false`; `pipeline`, `search`, `users` are `read_only_hint: true`; tools with a delete operation set `destructive_hint: true`.

### D4. Output conventions
JSON text content (no `structuredContent`, same as siblings).
- Lists use Keventer's envelope `{returned, total, truncated, note, <key>: […]}`; default limit 25, max 100; `note` names the filters to narrow by. Never truncate silently.
- Records serialise ids, enums as strings, money as strings with 2 decimals (USD), dates ISO-8601, consultants as `{id, name}`, polymorphic links as `{type, id, name}`, plus `url` to the web page so the user can jump in.
- `get` includes related data at one level (prospect → proposals, tasks, last 10 activity entries; customer → contacts, proposals, tasks).
- Errors are a normal tool result `{status: "error", errors: [...]}`.

### D5. Writes: confirm two-step with savepoint (Keventer's `ContentWriteService` + `WriteInSavepoint`)
`McpWrite` service: runs the operation inside `transaction(requires_new: true)`; with `confirm=false` it validates and rolls back, returning `{status: "preview", changes: {field: [old, new]}, warnings, errors, note: "Nothing was saved…"}`; with `confirm=true` it commits and returns `{status: "saved", record, url}`. Savepoint is needed because `collaborating_consultant_ids=` writes immediately and because `convert` touches several records. `after_commit` callbacks (activity logs, revenue recalculation) don't fire on rollback, so previews leave no trace.
Writes reuse existing domain code: `ConvertProspectService`, `Proposal#claim!`, `Task#mark_done!` / `#cancel!`, `log_touchpoint`. System events created by MCP writes carry `user: current_user` where the model API allows it.

### D6. Long text edits
`description` / `notes` on proposals and prospects accept Keventer's `replacements: [{find, replace}]` (fails if `find` is missing or ambiguous) and `clear: [fields]`, so Claude doesn't resend whole texts.

### D7. Instructions
`McpServerInstructions::TEXT` (Spanish, like siblings): the suggestion nudge, the confirm rule, and CRM invariants:
- converting a prospect is one-way and makes it read-only; work on the customer afterwards;
- sent proposals are never deleted — close them as won/lost/no_response with a reason;
- unclaimed inbound leads (owned by Intake) are taken with `proposals operation=claim`;
- touchpoints are append-only — log a new one instead of editing;
- resolve consultant names with `users` before assigning;
- money is USD.

### D7b. Persistent web session
Not MCP, but in the same path: the Rails cookie session had no `expire_after`, so it was a browser-session cookie and everyone signed in again after closing the browser (and again before authorizing a connector). `session_store :cookie_store, expire_after: 30.days` — sliding, since every response re-issues the cookie. Deactivation still applies on the next request.

### D8. Suggestions and admin
`McpSuggestion` follows Fugazzeta's richer model (string status pending/tracked/done/dismissed, `author`, `resolved_by`, `resolved_at`, `triage!` requiring a resolution). Admin pages under `/admin/mcp_suggestions` and `/admin/mcp_connections` in plain Rails + Tailwind (no ActiveAdmin). Revoking a connection revokes **all** tokens of that client for that user (so a live refresh token can't mint new ones).

## Risks / Trade-offs

- **fast-mcp is SSE-first; Streamable HTTP is our monkeypatch.** → Same patch already proven in two apps; covered by request tests (initialize, notifications 202, tools/list, tools/call, 405, 401).
- **Claude may write wrong data at scale.** → confirm two-step, no bulk operations, no messaging; every write logs to ActivityLog through existing callbacks.
- **Tool schema size.** → schema compaction (D3) and short descriptions; check `tools/list` size in a test.
- **Session return-to on login** could become an open redirect. → only store same-site paths (`/…`, never `//…` or backslashes); tested.
- **`record.reload` inside a write clears `previous_changes`**, which the `after_commit` callbacks (activity log, revenue recalculation) read. → the answer is built from a fresh `find`, never by reloading the record being written; tested by "confirmed writes log their activity".

## Migration Plan

1. Deploy gems + migrations + endpoints (no client knows the URL yet).
2. Connect from claude.ai as a custom connector `https://<crm-host>/mcp`; verify with an admin account.
3. Announce to the team with `docs/mcp.md`. Rollback: remove the route/middleware; Doorkeeper tables can stay.

## Open Questions

- Include `conversations` read-only (list/get, no sending) in v1? Implemented: no.
- Should `delete` be offered at all through MCP (tasks, contacts, draft proposals)? Implemented: yes, with `destructive_hint` and confirm.
