class Message < ApplicationRecord
  belongs_to :conversation, touch: true
  # Who wrote an outbound message or note from the CRM. Nil for inbound messages and for
  # outbound ones the CRM didn't author (see #author_label).
  belongs_to :user, optional: true
  has_one_attached :file

  # Outbound uploads only; inbound media comes from Meta, which enforces its own limits.
  MAX_UPLOAD_SIZE = 16.megabytes
  validate :file_size_within_limit, if: -> { outbound? && file.attached? }

  enum :direction, { inbound: 0, outbound: 1 }
  enum :message_type, { text: 0, image: 1, audio: 2, video: 3, document: 4, sticker: 5, location: 6, reaction: 7, note: 8 }

  validates :direction, presence: true
  validates :sent_at, presence: true
  validates :content, presence: true, if: -> { text? || note? }

  after_create :update_conversation_last_message_at
  after_create_commit :broadcast_message
  after_create_commit :notify_assigned_user, if: :inbound?

  # Set in metadata["origin"] by whatever creates an outbound message without a user.
  AUTOMATED_ORIGINS = %w[welcome auto_disconnect].freeze
  PAGE_ECHO_ORIGIN = "page_echo".freeze

  # WhatsApp delivery statuses Meta reports for outbound messages, in the order
  # they happen. Meta may deliver them out of order, so a status never moves
  # back (a late "delivered" does not undo "read"); "failed" always wins.
  DELIVERY_STATUSES = %w[sent delivered read failed].freeze
  validates :delivery_status, inclusion: { in: DELIVERY_STATUSES }, allow_nil: true

  after_update_commit :broadcast_delivery_status, if: :saved_change_to_delivery_status?

  # status: one of DELIVERY_STATUSES (others, like "played", are ignored).
  # error: the first of Meta's errors for a failure ({code, title, message, ...}).
  def record_delivery_status!(status, error: nil)
    return unless DELIVERY_STATUSES.include?(status)
    return if delivery_failed?

    current_rank = delivery_status ? DELIVERY_STATUSES.index(delivery_status) : -1
    return if status != "failed" && DELIVERY_STATUSES.index(status) <= current_rank

    attributes = { delivery_status: status }
    if status == "failed"
      attributes[:metadata] = (metadata.is_a?(Hash) ? metadata : {}).merge("delivery_error" => delivery_error_from(error))
    end
    update!(attributes)
  end

  def delivery_failed?
    delivery_status == "failed"
  end

  # Why Meta could not deliver it, for display: the error title (or message, or code).
  def delivery_error_reason
    error = metadata.is_a?(Hash) ? metadata["delivery_error"] : nil
    return unless error.is_a?(Hash)

    error["title"].presence || error["message"].presence || (error["code"] && "error #{error["code"]}")
  end

  # Who sent an outbound message, for display. Nil when unknown: inbound messages, and
  # outbound ones created before authors were recorded.
  def author_label
    return unless outbound?
    return user.display_name if user

    origin = metadata.is_a?(Hash) ? metadata["origin"] : nil
    if AUTOMATED_ORIGINS.include?(origin)
      "Automatic"
    elsif origin == PAGE_ECHO_ORIGIN
      "Sent from #{conversation.platform.capitalize}"
    end
  end

  private

  def delivery_error_from(error)
    return {} unless error.is_a?(Hash)

    { "code" => error["code"], "title" => error["title"], "message" => error["message"],
      "details" => error.dig("error_data", "details") }.compact
  end

  def broadcast_delivery_status
    broadcast_replace_to(conversation, target: self, partial: "conversations/message", locals: { message: self })
  end

  def update_conversation_last_message_at
    conversation.update_column(:last_message_at, sent_at) if sent_at > (conversation.last_message_at || Time.at(0))
  end

  def broadcast_message
    broadcast_append_to(
      conversation,
      target: "messages",
      partial: "conversations/message",
      locals: { message: self }
    )
    broadcast_replace_to(
      "conversations",
      target: "conversation_#{conversation_id}",
      partial: "conversations/conversation_row",
      locals: { conversation: conversation.reload }
    )
  end

  def notify_assigned_user
    return unless conversation.assigned_user

    broadcast_append_to(
      [ conversation.assigned_user, :notifications ],
      target: "global-notifications",
      partial: "conversations/message_alert",
      locals: { message: self }
    )
  end

  def file_size_within_limit
    return if file.blob.byte_size <= MAX_UPLOAD_SIZE

    errors.add(:file, "is too large (maximum is #{MAX_UPLOAD_SIZE / 1.megabyte} MB)")
  end
end
