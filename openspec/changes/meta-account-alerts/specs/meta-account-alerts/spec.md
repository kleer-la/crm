## ADDED Requirements

### Requirement: Record WhatsApp Business Account notifications
When the Meta webhook receives a `whatsapp_business_account` change whose `field` is not `messages`, the system SHALL store a `MetaAlert` with the platform, the field, the raw `value` as payload, the time received, a severity (`critical`, `warning` or `info`) and a one-line Spanish summary. The fields `account_alerts`, `account_update`, `account_review_update`, `phone_number_quality_update`, `phone_number_name_update`, `message_template_status_update`, `template_category_update`, `message_template_quality_update`, `business_capability_update` and `security` SHALL get a summary specific to their payload; any other field, or a payload of unexpected shape, SHALL get a generic summary naming the field with a compact payload excerpt. The webhook SHALL answer `200` even if recording fails.

#### Scenario: Template rejected
- **WHEN** Meta sends `message_template_status_update` with `event: REJECTED`, `message_template_name: bienvenida` and `reason: INVALID_FORMAT`
- **THEN** a `MetaAlert` is stored with severity `warning` and summary "Plantilla «bienvenida» rechazada: INVALID_FORMAT"

#### Scenario: Template quality drops
- **WHEN** Meta sends `message_template_quality_update` from `GREEN` to `YELLOW`
- **THEN** the summary says the quality dropped from GREEN to YELLOW, with severity `warning` (`critical` when it reaches RED)

#### Scenario: Unknown field
- **WHEN** Meta sends a change with a field the system does not know
- **THEN** a `MetaAlert` is stored with a generic summary containing the field name and a payload excerpt

#### Scenario: Recording fails
- **WHEN** storing the alert raises an error
- **THEN** the error is logged and the webhook still answers `200`

### Requirement: Announce notifications on Telegram
Each stored `MetaAlert` SHALL be announced on the team's Telegram chat from a background job, with an icon by severity, the platform, the summary (HTML-escaped) and a link to the admin alerts page filtered by its field.

#### Scenario: Alert announced
- **WHEN** a `phone_number_quality_update` alert is stored
- **THEN** a Telegram job is enqueued and sends "⚠️ WhatsApp: <summary>" with a link to `/admin/meta_alerts?field=phone_number_quality_update`

### Requirement: Admins review and acknowledge alerts
Admins SHALL see the alerts at **Meta alerts** (`/admin/meta_alerts`, admin section of the sidebar), newest first, filterable by field, and SHALL be able to acknowledge each one, which records who and when. Consultants SHALL NOT access the page. The admin-only MCP tool `meta_alerts` SHALL list the unacknowledged alerts (all with `all: true`, filterable by `field`) and acknowledge one, as a preview unless `confirm: true`.

#### Scenario: Acknowledge from the web
- **WHEN** an admin clicks Acknowledge on an alert
- **THEN** the alert records the admin and the time, and the list keeps the current field filter

#### Scenario: Acknowledge through MCP
- **WHEN** an admin calls `meta_alerts` with `operation: acknowledge` and no `confirm`
- **THEN** the answer is a preview and the alert stays unacknowledged; with `confirm: true` it is saved

#### Scenario: Consultant kept out
- **WHEN** a consultant opens `/admin/meta_alerts` or calls `meta_alerts`
- **THEN** the page redirects and the tool is not authorized
