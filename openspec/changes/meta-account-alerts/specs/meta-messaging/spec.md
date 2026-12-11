## ADDED Requirements

### Requirement: Delivery status of outbound WhatsApp messages
When the Meta webhook receives a WhatsApp `messages` change carrying `statuses` (and no `messages`), the system SHALL record each status (`sent`, `delivered`, `read`, `failed`) in `delivery_status` of the outbound message whose `external_message_id` matches. A status SHALL never move back (a late `delivered` does not undo `read`) and `failed` SHALL stick. A failure SHALL keep Meta's first error (code, title, message, details) in the message metadata, and the conversation view SHALL show "Not delivered: <reason>" under that message. Statuses for unknown message ids SHALL be ignored, and the webhook SHALL answer `200`.

#### Scenario: Failed message
- **WHEN** Meta reports `status: failed` with error title "Message undeliverable" for an outbound message the CRM sent
- **THEN** the message's `delivery_status` is `failed` and the conversation shows "Not delivered: Message undeliverable" under it

#### Scenario: Out-of-order statuses
- **WHEN** Meta reports `read` and then `sent` for the same message
- **THEN** `delivery_status` stays `read`

#### Scenario: Unknown message id
- **WHEN** Meta reports a status for an id no message has
- **THEN** nothing changes and the webhook answers `200`
