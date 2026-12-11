# MCP server

The CRM exposes a remote MCP server at `https://crm.kleer.la/mcp`, so Claude
(claude.ai, Claude Desktop, Claude Code) can read and operate the CRM on your
behalf. It is built like the Keventer and Fugazzeta servers: same gems, same
transport, same OAuth, same conventions. If you know one, you know the three.

## Connecting

- **claude.ai / Claude Desktop**: Settings → Connectors → Add custom connector,
  URL `https://crm.kleer.la/mcp`. Claude opens the CRM login (Google) and a
  consent screen; allow it.
- **Claude Code**: `claude mcp add --transport http crm https://crm.kleer.la/mcp`,
  then `/mcp` to authenticate.

Only active consultants and admins can connect. Each person sees and revokes
their connections at **Claude (MCP)** in the sidebar (`/admin/mcp_connections`);
admins see everyone's. Deactivating a user cuts their connections off at the
next request.

After deploying new or changed tools, reconnect the connector: clients cache
the tool list.

## How it works

- **Transport** (`lib/middleware/mcp_token_transport.rb`): fast-mcp 1.6 plus a
  stateless Streamable HTTP layer — `POST /mcp` JSON in, JSON out; a
  notification answers 202; `GET` 405; `DELETE` 200. Security headers, 300
  requests/min per IP, and a 500 guard that never leaks the exception.
  `initialize` carries `McpServerInstructions::TEXT`.
- **OAuth 2.1** (Doorkeeper, `config/initializers/doorkeeper.rb`): dynamic client
  registration (`POST /oauth/register`), PKCE S256 only, public clients,
  refresh tokens, `.well-known/oauth-authorization-server` and
  `.well-known/oauth-protected-resource`. Access tokens last 1 day. A 401 with a
  stale token says `error="invalid_token"`, so clients refresh instead of asking
  you to log in again. Using a refreshed token revokes the old refresh token
  (`OauthAccess`).
- **Tools** (`app/tools/`): one tool per entity with an `operation` argument
  (claude.ai shows each tool as a permission toggle):
  `prospects`, `customers`, `contacts`, `proposals`, `tasks`, `activity`,
  `pipeline`, `search`, `users`, `conversations` (read-only, Instagram only:
  `ConversationsTool::PLATFORMS`; no sending), `suggest_mcp_improvement`, and
  admin-only `mcp_suggestions`, `oauth_clients` and `meta_alerts` (WhatsApp
  Business Account notifications from Meta: list, acknowledge).

## Conventions for tools

- Subclass `AuthenticatedTool`; declare `operations :list, :get, ...` (the first
  is the default) and implement each as a private method. Unknown operations and
  unknown arguments answer with the valid ones.
- Reuse the models and services the web UI uses. Never re-implement a business
  rule in a tool; move it to the model if it lives in a controller (as was done
  with `Contact#remove!`).
- **Writes use `write(record, confirm:, action:) { ... }`**: the operation really
  runs inside a savepoint and is rolled back unless `confirm: true`. The preview
  is what saving would do, with a field diff, and leaves no rows and no activity
  logs. Raise with `refuse!("...")` for domain refusals; `RecordInvalid` becomes
  `{status: "error", errors: [...]}`.
- **Lists** use `listing(key, scope, limit:, narrow:)`: 25 by default, max 100,
  with `total`, `truncated` and a note naming the filters. Never truncate
  silently.
- **Output** is JSON text built with `McpPresenter`: enums as strings, money as
  `"1234.50"` (USD), ISO dates, people `{id, name}`, links `{type, id, name}`,
  and the web `url`.
- Long texts (proposal description/notes) accept `replacements` (find/replace in
  place, fails on missing or ambiguous matches) and `clear`.
- Annotations: read-only by default; tools that write set
  `read_only_hint: false`, and `destructive_hint: true` if they can delete.
- Invariants Claude must know go in `McpServerInstructions` — chats load no
  skills.

## Feedback loop

The instructions ask Claude to call `suggest_mcp_improvement` when a tool was
missing or an answer made it guess. Admins triage suggestions at
**MCP suggestions** (`/admin/mcp_suggestions`) or with the `mcp_suggestions` tool.

## Tests

`test/support/mcp_test_helper.rb`: `call_tool(ToolClass, user:, **args)` runs a
tool with a real token (authorize blocks included); `mcp_rpc` posts JSON-RPC to
`/mcp`. Endpoint and OAuth flows: `test/integration/mcp_*_test.rb`; tools:
`test/tools/`.
