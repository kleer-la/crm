# Friction Claude reported while using the MCP server (a missing tool, an
# answer that made it guess), triaged by admins. Same contract as Keventer's
# and Fugazzeta's.
class McpSuggestion < ApplicationRecord
  STATUSES = %w[pending tracked done dismissed].freeze

  belongs_to :author, class_name: "User"
  belongs_to :resolved_by, class_name: "User", optional: true

  validates :friction, presence: true
  validates :status, inclusion: { in: STATUSES }
  validate :resolution_explains_triage

  scope :pending, -> { where(status: "pending") }

  # Moving it out of pending says what was done about it; back to pending
  # reopens it.
  def triage!(status:, resolution:, by:)
    if status == "pending"
      update!(status: status, resolution: nil, resolved_by: nil, resolved_at: nil)
    else
      update!(status: status, resolution: resolution, resolved_by: by, resolved_at: Time.current)
    end
  end

  private

  def resolution_explains_triage
    errors.add(:resolution, "is required unless the suggestion is pending") if status != "pending" && resolution.blank?
  end
end
