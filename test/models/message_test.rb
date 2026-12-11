require "test_helper"
require "turbo/broadcastable/test_helper"

class MessageTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  test "rejects outbound attachments over the size limit" do
    message = build(:message, :outbound, message_type: :document, content: "[Document]")
    message.file.attach(io: StringIO.new("x" * (Message::MAX_UPLOAD_SIZE + 1)), filename: "big.pdf", content_type: "application/pdf")

    assert_not message.valid?
    assert_includes message.errors[:file], "is too large (maximum is 16 MB)"
  end

  test "allows outbound attachments within the size limit" do
    message = build(:message, :outbound, message_type: :document, content: "[Document]")
    message.file.attach(io: StringIO.new("small"), filename: "ok.pdf", content_type: "application/pdf")

    assert message.valid?
  end

  test "does not limit inbound media size" do
    message = build(:message, message_type: :document, content: "[Document]")
    message.file.attach(io: StringIO.new("x" * (Message::MAX_UPLOAD_SIZE + 1)), filename: "big.pdf", content_type: "application/pdf")

    assert message.valid?
  end

  test "valid message" do
    message = build(:message)
    assert message.valid?
  end

  test "requires conversation" do
    message = build(:message, conversation: nil)
    assert_not message.valid?
  end

  test "requires direction" do
    message = build(:message, direction: nil)
    assert_not message.valid?
    assert_includes message.errors[:direction], "can't be blank"
  end

  test "requires sent_at" do
    message = build(:message, sent_at: nil)
    assert_not message.valid?
    assert_includes message.errors[:sent_at], "can't be blank"
  end

  test "requires content for text messages" do
    message = build(:message, message_type: :text, content: nil)
    assert_not message.valid?
    assert_includes message.errors[:content], "can't be blank"
  end

  test "does not require content for non-text messages" do
    message = build(:message, message_type: :image, content: nil)
    assert message.valid?
  end

  test "updates conversation last_message_at on create" do
    conversation = create(:conversation, last_message_at: 1.day.ago)
    now = Time.current
    create(:message, conversation: conversation, sent_at: now)

    assert_in_delta now.to_f, conversation.reload.last_message_at.to_f, 1
  end

  test "requires content for note messages" do
    message = build(:message, message_type: :note, content: nil)
    assert_not message.valid?
    assert_includes message.errors[:content], "can't be blank"
  end

  test "note message type is valid" do
    message = build(:message, message_type: :note, content: "Internal note", direction: :outbound)
    assert message.valid?
  end

  test "does not overwrite newer last_message_at" do
    conversation = create(:conversation, last_message_at: Time.current)
    original = conversation.last_message_at

    create(:message, conversation: conversation, sent_at: 2.days.ago)

    assert_in_delta original.to_f, conversation.reload.last_message_at.to_f, 1
  end

  test "notifies the assigned user on an inbound message" do
    user = create(:user)
    conversation = create(:conversation, assigned_user: user)

    assert_turbo_stream_broadcasts [ user, :notifications ] do
      create(:message, conversation: conversation, direction: :inbound)
    end
  end

  test "does not notify on an outbound message" do
    user = create(:user)
    conversation = create(:conversation, assigned_user: user)

    assert_no_turbo_stream_broadcasts [ user, :notifications ] do
      create(:message, conversation: conversation, direction: :outbound)
    end
  end

  test "does not notify when the conversation is unassigned" do
    conversation = create(:conversation, assigned_user: nil)

    assert_nothing_raised do
      create(:message, conversation: conversation, direction: :inbound)
    end
  end

  test "author_label names the user who sent an outbound message" do
    user = create(:user, name: "Juana Perez")
    assert_equal "Juana Perez", build(:message, :outbound, user: user).author_label
  end

  test "author_label is Automatic for welcome and auto-disconnect messages" do
    %w[welcome auto_disconnect].each do |origin|
      assert_equal "Automatic", build(:message, :outbound, metadata: { "origin" => origin }).author_label
    end
  end

  test "author_label is nil for inbound and for outbound messages of unknown origin" do
    assert_nil build(:message, direction: :inbound).author_label
    assert_nil build(:message, :outbound).author_label
  end

  test "author is kept as nil when the user is deleted" do
    user = create(:user)
    message = create(:message, :outbound, user: user)
    user.delete
    assert_nil message.reload.user_id
  end

  test "record_delivery_status! moves forward only, and failed wins and sticks" do
    message = create(:message, :outbound)
    message.record_delivery_status!("sent")
    assert_equal "sent", message.delivery_status
    message.record_delivery_status!("read")
    message.record_delivery_status!("delivered")
    assert_equal "read", message.reload.delivery_status

    message.record_delivery_status!("failed", error: { "code" => 131026, "title" => "Message undeliverable",
                                                       "error_data" => { "details" => "Receiver is incapable" } })
    message.record_delivery_status!("delivered")
    message.reload
    assert message.delivery_failed?
    assert_equal({ "code" => 131026, "title" => "Message undeliverable", "details" => "Receiver is incapable" },
                 message.metadata["delivery_error"])
    assert_equal "Message undeliverable", message.delivery_error_reason
  end

  test "record_delivery_status! ignores statuses it does not track" do
    message = create(:message, :outbound)
    message.record_delivery_status!("played")
    assert_nil message.reload.delivery_status
  end

  test "delivery_status must be a known value" do
    message = build(:message, :outbound, delivery_status: "lost")
    assert_not message.valid?
  end
end
