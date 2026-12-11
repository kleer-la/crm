# Project Instructions

## Project

Internal consulting CRM for a small team (6-15 people).

## Tech Stack

- Rails 8, PostgreSQL, Hotwire (Turbo + Stimulus), Tailwind CSS
- Auth: Google OAuth via omniauth-google-oauth2 (no Devise)
- Background jobs: Solid Queue

## Domain Rules

- Monetary values in USD, stored as decimal(12,2)
- Prospects have inline contact fields (primary_contact_name, email, phone) — no Contact association
- Customers have many Contacts (with primary flag enforcement)
- Prospects convert to Customers (becomes read-only), never the reverse
- Proposals are polymorphically linked to Prospects or Customers
- Customer total_revenue is auto-calculated from Won proposal estimated_values
- Tasks are polymorphically linked to Prospects, Customers, or Proposals
- ActivityLog is append-only (immutable after creation)
- Admins manage users, imports, and canned responses; consultants have full CRUD access to all prospects, customers, proposals, tasks, and contacts (flat team — no record-level scoping)

## Testing

- Minitest (model, controller, and integration tests)
- FactoryBot for test data
- Test models for validations, associations, callbacks, and scopes
- Test controllers for CRUD actions, authorization, and edge cases
- Test service objects for happy path and error scenarios
- Run `bin/ci` after completing each task group to verify tests, style, and security checks pass

## Style

- Keep code simple and direct; avoid over-engineering
- Follow Rails conventions
- Prefer Hotwire (Turbo Frames/Streams + Stimulus) over custom JS

## UI Conventions

- Form labels: use the `shared/form_field`, `shared/consultant_select`, and `shared/consultant_multi_select` partials — they handle labels, optional tags, and error states
- Required vs optional fields: do **not** use asterisks (`*`). Instead, mark optional fields with a muted `optional` badge inline next to the label. Required is the default expectation.
- Inline labels (outside shared partials) should follow the same convention: no asterisk, add `<span class="text-xs text-slate-400 font-normal">optional</span>` for optional fields
- Label casing: use sentence case for all labels — only the first word is capitalised (e.g. "Responsible consultant", "Collaborating consultants", "Expected close date"). Never title-case multi-word labels.
- Index table columns: use short labels — prefer "Responsible" over "Responsible consultant" when the context is clear. Full labels ("Responsible consultant", "Collaborating consultants") are appropriate on show and edit pages where both fields appear together.

## MCP server

The CRM exposes a remote MCP server (`/mcp`, OAuth 2.1 via Doorkeeper, tools in `app/tools/`), aligned with Keventer and Fugazzeta. Read `docs/mcp.md` before touching it. In short:
- One tool per entity with an `operation` argument; subclass `AuthenticatedTool`.
- Writes go through `write(...)`: preview by default, saved only with `confirm: true`.
- Business rules live in models/services, never in tools.
- Domain invariants Claude must respect go in `McpServerInstructions`.

## Documentation Lookup

When working with libraries, frameworks, or tools in this project, use the Context7 MCP server to fetch up-to-date documentation before relying on training knowledge. This is especially important for:
- Rails APIs and configuration
- Gem usage and configuration
- Any library where the exact API or behavior matters
If documentation lookup fails, validate with a quick local grep + bundle exec rails console check before commit.

Call `resolve-library-id` first to get the library ID, then `query-docs` to retrieve relevant documentation.

## Skills as Commands

Skills in `.agents/skills/` are exposed as opencode slash commands via files in `.opencode/commands/`.

**After adding/updating a skill** (via `skills-lock.json` or manually), run:
```
scripts/sync-skills.sh
```
This creates a command file for any new skill that lacks one. Existing hand-crafted commands are preserved.

**Git hooks / automation:** Add it to `bin/setup` to sync on every `bin/setup` invocation, or create a post-merge/post-checkout git hook.
