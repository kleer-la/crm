## Why

The Meta webhook drops every change that is not an inbound message. WhatsApp Business Account notifications — a number flagged for quality, a template rejected or paused, an account restriction — arrive and vanish, so the team finds out only when messages stop going out. Delivery receipts are dropped too: when Meta fails to deliver a message the CRM sent, the conversation shows it as if it had arrived.

## What Changes

- The webhook stores each WhatsApp Business Account notification (any `changes[].field` other than `messages`) as a `MetaAlert` with a Spanish one-line summary and a severity (critical / warning / info), and announces it on the team's Telegram chat from a background job (`TelegramMetaAlertJob`). Known fields (`account_alerts`, `account_update`, `account_review_update`, `phone_number_quality_update`, `phone_number_name_update`, `message_template_status_update`, `template_category_update`, `message_template_quality_update`, `business_capability_update`, `security`) get a specific summary; anything else gets a generic one with a payload excerpt.
- Admin screen **Meta alerts** (`/admin/meta_alerts`): newest first, filter by field, Acknowledge.
- Admin-only MCP tool `meta_alerts`: list, acknowledge (preview unless `confirm: true`).
- WhatsApp `statuses` (field `messages`, no `messages` in the value) update `messages.delivery_status` (sent / delivered / read / failed) of the outbound message with that `external_message_id`; a failure keeps Meta's error in `metadata["delivery_error"]`, and the conversation shows "Not delivered: <reason>" under the message. Statuses never move back; unknown ids are ignored.
- Processing a status or a notification never makes the webhook fail: errors are logged and Meta gets 200.

Non-goals:

- Retrying failed messages, or alerting on Telegram per failed message.
- Instagram / Messenger delivery or account notifications.
- Subscribing the app to the webhook fields (done by hand in the Meta dashboard).

## Capabilities

### New Capabilities

- `meta-account-alerts`: recording, announcing and acknowledging WhatsApp Business Account notifications.

### Modified Capabilities

- `meta-messaging`: delivery statuses of outbound WhatsApp messages (added requirement).

## Impact

- New table `meta_alerts`; new column `messages.delivery_status`.
- `MetaWebhookService`, `Message`, conversation message partial, admin sidebar, MCP tool list and `docs/mcp.md`.
- Meta dashboard: the WhatsApp app must be subscribed to the notification fields for them to arrive.
