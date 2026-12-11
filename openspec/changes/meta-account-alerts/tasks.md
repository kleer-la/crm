## 1. Storage

- [x] 1.1 Migration `meta_alerts` (platform, field, severity, summary, payload jsonb, received_at, acknowledged_at, acknowledged_by) and `messages.delivery_status`; hand-edit `db/schema.rb` and copy it over the cable/cache/queue schemas
- [x] 1.2 `MetaAlert` model (`record!`, `acknowledge!`, scopes) with tests
- [x] 1.3 `Message#record_delivery_status!` (forward only, failed sticks, error in metadata) with tests

## 2. Webhook

- [x] 2.1 `MetaAlertSummary`: severity and Spanish summary per known field, generic fallback, with tests
- [x] 2.2 `MetaWebhookService`: WABA notifications → `MetaAlert` + `TelegramMetaAlertJob`; `statuses` → delivery status; errors logged, never raised
- [x] 2.3 `TelegramMetaAlertJob` with tests
- [x] 2.4 Service and controller tests: each field, unknown field, failed / delivered / read statuses, unknown id, 200 answers

## 3. UI

- [x] 3.1 Admin `Meta alerts` page (newest first, filter by field, Acknowledge) and sidebar link, with controller tests
- [x] 3.2 "Not delivered: <reason>" under a failed outbound message; subtle check for delivered / read

## 4. MCP

- [x] 4.1 Admin-only `meta_alerts` tool (list, acknowledge via `write`) with tests
- [x] 4.2 Update the tools list assertion and `docs/mcp.md`
- [x] 4.3 Run the test suite and `bin/ci`
