# A WhatsApp Business Account notification Meta sent to the webhook (number
# quality, template reviews, account restrictions...). Recorded as received,
# announced on Telegram, and acknowledged by an admin once handled.
class MetaAlert < ApplicationRecord
  belongs_to :acknowledged_by, class_name: "User", optional: true

  validates :platform, :field, :summary, :received_at, presence: true
  validates :severity, inclusion: { in: MetaAlertSummary::SEVERITIES }

  scope :newest_first, -> { order(received_at: :desc, id: :desc) }
  scope :unacknowledged, -> { where(acknowledged_at: nil) }

  # Records a webhook change, described for people.
  def self.record!(field:, value:, platform: "whatsapp", received_at: Time.current)
    described = MetaAlertSummary.for(field, value)
    create!(platform: platform, field: field, severity: described.severity, summary: described.summary,
            payload: value.is_a?(Hash) ? value : { "value" => value }, received_at: received_at)
  end

  def acknowledged?
    acknowledged_at.present?
  end

  # Idempotent: the first admin to acknowledge it is the one recorded.
  def acknowledge!(by:)
    return if acknowledged?

    update!(acknowledged_at: Time.current, acknowledged_by: by)
  end
end
