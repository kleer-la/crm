require "test_helper"

class MetaWebhookServiceTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "processes whatsapp text message" do
    payload = whatsapp_payload("text", { "body" => "Hi there" })

    results = MetaWebhookService.process(payload)
    assert_equal 1, results.size

    result = results.first
    assert_equal "whatsapp", result.conversation.platform
    assert_equal "5491155500001", result.conversation.external_contact_id
    assert_equal "Juan", result.conversation.contact_name
    assert result.conversation.open?

    assert_equal "inbound", result.message.direction
    assert_equal "Hi there", result.message.content
    assert_equal "text", result.message.message_type
  end

  test "processes whatsapp image message" do
    payload = whatsapp_payload("image", { "caption" => "Check this", "id" => "img_1" })

    results = MetaWebhookService.process(payload)
    message = results.first.message

    assert_equal "image", message.message_type
    assert_equal "Check this", message.content
  end

  test "processes whatsapp image without caption" do
    payload = whatsapp_payload("image", { "id" => "img_1" })

    results = MetaWebhookService.process(payload)
    assert_equal "[Image]", results.first.message.content
  end

  test "enqueues media download for whatsapp image message" do
    payload = whatsapp_payload("image", { "id" => "img_1" })

    assert_enqueued_with(job: WhatsappMediaDownloadJob) do
      MetaWebhookService.process(payload)
    end
  end

  test "does not enqueue media download for whatsapp text message" do
    payload = whatsapp_payload("text", { "body" => "Hi there" })

    assert_no_enqueued_jobs(only: WhatsappMediaDownloadJob) do
      MetaWebhookService.process(payload)
    end
  end

  test "enqueues welcome for a whatsapp message that opens a new conversation" do
    payload = whatsapp_payload("text", { "body" => "Hola" })

    assert_enqueued_with(job: WelcomeMessageJob) do
      MetaWebhookService.process(payload)
    end
  end

  test "does not enqueue welcome for an existing conversation" do
    create(:conversation, platform: :whatsapp, external_contact_id: "5491155500001")
    payload = whatsapp_payload("text", { "body" => "Hola de nuevo" })

    assert_no_enqueued_jobs(only: WelcomeMessageJob) do
      MetaWebhookService.process(payload)
    end
  end

  test "request_welcome enqueues welcome without creating a message" do
    payload = whatsapp_payload("request_welcome", nil)
    payload["entry"][0]["changes"][0]["value"]["messages"][0].delete("request_welcome")

    assert_enqueued_with(job: WelcomeMessageJob) do
      assert_no_difference -> { Message.count } do
        results = MetaWebhookService.process(payload)
        assert_nil results.first.message
        assert_equal "whatsapp", results.first.conversation.platform
      end
    end
  end

  test "enqueues telegram alert for a whatsapp message that opens a new conversation" do
    payload = whatsapp_payload("text", { "body" => "Hola" })

    assert_enqueued_with(job: TelegramNewConversationJob) do
      MetaWebhookService.process(payload)
    end
  end

  test "does not enqueue telegram alert for an existing conversation" do
    create(:conversation, platform: :whatsapp, external_contact_id: "5491155500001")
    payload = whatsapp_payload("text", { "body" => "Hola de nuevo" })

    assert_no_enqueued_jobs(only: TelegramNewConversationJob) do
      MetaWebhookService.process(payload)
    end
  end

  test "request_welcome that opens a new conversation enqueues telegram alert" do
    payload = whatsapp_payload("request_welcome", nil)
    payload["entry"][0]["changes"][0]["value"]["messages"][0].delete("request_welcome")

    assert_enqueued_with(job: TelegramNewConversationJob) do
      MetaWebhookService.process(payload)
    end
  end

  test "enqueues welcome for a new instagram conversation when enabled" do
    Setting.set("ig_welcome_enabled", "true")
    payload = instagram_payload("text", { "text" => "Hola" })

    assert_enqueued_with(job: WelcomeMessageJob) do
      MetaWebhookService.process(payload)
    end
  end

  test "does not enqueue instagram welcome when the setting is off" do
    payload = instagram_payload("text", { "text" => "Hola" })

    assert_no_enqueued_jobs(only: WelcomeMessageJob) do
      MetaWebhookService.process(payload)
    end
  end

  test "does not enqueue welcome for an existing instagram conversation" do
    Setting.set("ig_welcome_enabled", "true")
    create(:conversation, :instagram, external_contact_id: "ig_sender_001")
    payload = instagram_payload("text", { "text" => "Hola de nuevo" })

    assert_no_enqueued_jobs(only: WelcomeMessageJob) do
      MetaWebhookService.process(payload)
    end
  end

  test "does not enqueue welcome for an outbound echo that creates a conversation" do
    Setting.set("ig_welcome_enabled", "true")
    payload = instagram_payload("text", { "text" => "auto-reply" })
    payload["entry"][0]["messaging"][0]["sender"]["id"] = "IG_BIZ_ID"
    payload["entry"][0]["messaging"][0]["recipient"]["id"] = "ig_user_x"

    assert_no_enqueued_jobs(only: WelcomeMessageJob) do
      MetaWebhookService.process(payload)
    end
  end

  test "marks an outbound echo as sent from the platform" do
    payload = instagram_payload("text", { "text" => "replied from the app" })
    payload["entry"][0]["messaging"][0]["sender"]["id"] = "IG_BIZ_ID"
    payload["entry"][0]["messaging"][0]["recipient"]["id"] = "ig_user_x"

    MetaWebhookService.process(payload)

    message = Message.find_by!(content: "replied from the app")
    assert message.outbound?
    assert_equal "Sent from Instagram", message.author_label
  end

  test "enqueues telegram alert for a new instagram conversation" do
    payload = instagram_payload("text", { "text" => "Hola" })

    assert_enqueued_with(job: TelegramNewConversationJob) do
      MetaWebhookService.process(payload)
    end
  end

  test "does not enqueue telegram alert for an outbound echo that creates a conversation" do
    payload = instagram_payload("text", { "text" => "auto-reply" })
    payload["entry"][0]["messaging"][0]["sender"]["id"] = "IG_BIZ_ID"
    payload["entry"][0]["messaging"][0]["recipient"]["id"] = "ig_user_x"

    assert_no_enqueued_jobs(only: TelegramNewConversationJob) do
      MetaWebhookService.process(payload)
    end
  end

  test "reuses existing conversation for same contact" do
    existing = create(:conversation, platform: :whatsapp, external_contact_id: "5491155500001")
    payload = whatsapp_payload("text", { "body" => "Hello again" })

    assert_no_difference "Conversation.count" do
      MetaWebhookService.process(payload)
    end

    assert_equal 1, existing.reload.messages.count
  end

  test "creates separate conversations for same contact on different platforms" do
    wa_payload = whatsapp_payload("text", { "body" => "WhatsApp message" })
    MetaWebhookService.process(wa_payload)

    ig_payload = instagram_payload("text", { "text" => "Instagram message" })
    MetaWebhookService.process(ig_payload)

    wa_conv = Conversation.find_by(platform: :whatsapp, external_contact_id: "5491155500001")
    ig_conv = Conversation.find_by(platform: :instagram, external_contact_id: "ig_sender_001")
    assert_not_nil wa_conv
    assert_not_nil ig_conv
    assert_not_equal wa_conv, ig_conv
  end

  test "updates contact_name on existing conversation" do
    existing = create(:conversation, platform: :whatsapp, external_contact_id: "5491155500001", contact_name: nil)
    payload = whatsapp_payload("text", { "body" => "Hi" })

    MetaWebhookService.process(payload)
    assert_equal "Juan", existing.reload.contact_name
  end

  test "ignores empty entries" do
    payload = { "object" => "whatsapp_business_account", "entry" => [] }

    results = MetaWebhookService.process(payload)
    assert_empty results
  end

  test "rejects duplicate external_message_id" do
    payload = whatsapp_payload_with_id("text", { "body" => "Hello" }, "wamid.dup_test")

    MetaWebhookService.process(payload)

    assert_raises(ActiveRecord::RecordNotUnique) do
      MetaWebhookService.process(payload)
    end
  end

  test "processes audio message" do
    payload = whatsapp_payload("audio", { "id" => "audio_1" })

    results = MetaWebhookService.process(payload)
    message = results.first.message

    assert_equal "audio", message.message_type
    assert_equal "[Audio]", message.content
  end

  test "processes video message with caption" do
    payload = whatsapp_payload("video", { "caption" => "My video", "id" => "vid_1" })

    results = MetaWebhookService.process(payload)
    message = results.first.message

    assert_equal "video", message.message_type
    assert_equal "My video", message.content
  end

  test "processes video message without caption" do
    payload = whatsapp_payload("video", { "id" => "vid_1" })

    results = MetaWebhookService.process(payload)
    assert_equal "[Video]", results.first.message.content
  end

  test "processes document message" do
    payload = whatsapp_payload("document", { "filename" => "report.pdf", "id" => "doc_1" })

    results = MetaWebhookService.process(payload)
    message = results.first.message

    assert_equal "document", message.message_type
    assert_equal "report.pdf", message.content
  end

  test "processes document message without filename" do
    payload = whatsapp_payload("document", { "id" => "doc_1" })

    results = MetaWebhookService.process(payload)
    assert_equal "[Document]", results.first.message.content
  end

  test "processes sticker message" do
    payload = whatsapp_payload("sticker", { "id" => "sticker_1" })

    results = MetaWebhookService.process(payload)
    message = results.first.message

    assert_equal "sticker", message.message_type
    assert_equal "[Sticker]", message.content
  end

  test "processes location message" do
    payload = whatsapp_payload("location", { "latitude" => -34.6037, "longitude" => -58.3816 })

    results = MetaWebhookService.process(payload)
    message = results.first.message

    assert_equal "location", message.message_type
    assert_equal "[Location: -34.6037, -58.3816]", message.content
  end

  test "processes reaction message" do
    payload = whatsapp_payload("reaction", { "emoji" => "👍", "message_id" => "wamid.orig" })

    results = MetaWebhookService.process(payload)
    message = results.first.message

    assert_equal "reaction", message.message_type
    assert_equal "👍", message.content
  end

  # --- WhatsApp Business Account notifications ---

  WABA_SAMPLES = {
    "account_alerts" => { "entity_type" => "PHONE_NUMBER", "entity_id" => "1",
                          "alert_info" => { "alert_severity" => "WARNING", "alert_status" => "ACTIVE",
                                            "alert_type" => "PROFILE_PICTURE_LOST", "alert_description" => "Profile picture lost" } },
    "account_update" => { "phone_number" => "5491155500000", "event" => "ACCOUNT_VIOLATION",
                          "violation_info" => { "violation_type" => "SCAM" } },
    "account_review_update" => { "decision" => "APPROVED" },
    "phone_number_quality_update" => { "display_phone_number" => "5491155500000", "event" => "FLAGGED", "current_limit" => "TIER_1K" },
    "phone_number_name_update" => { "display_phone_number" => "5491155500000", "decision" => "APPROVED",
                                    "requested_verified_name" => "Kleer", "rejection_reason" => nil },
    "message_template_status_update" => { "event" => "REJECTED", "message_template_id" => 1,
                                          "message_template_name" => "bienvenida", "message_template_language" => "es",
                                          "reason" => "INVALID_FORMAT" },
    "template_category_update" => { "message_template_id" => 1, "message_template_name" => "bienvenida",
                                    "message_template_language" => "es", "previous_category" => "UTILITY",
                                    "new_category" => "MARKETING" },
    "message_template_quality_update" => { "previous_quality_score" => "GREEN", "new_quality_score" => "YELLOW",
                                           "message_template_id" => 1, "message_template_name" => "bienvenida",
                                           "message_template_language" => "es" },
    "business_capability_update" => { "max_daily_conversations_per_business" => "TIER_2K", "max_phone_numbers_per_waba" => 2 },
    "security" => { "display_phone_number" => "5491155500000", "event" => "PIN_CHANGED" }
  }.freeze

  WABA_SAMPLES.each do |field, value|
    test "#{field} is stored as a meta alert and announced on telegram" do
      assert_difference -> { MetaAlert.count }, 1 do
        assert_enqueued_with(job: TelegramMetaAlertJob) do
          assert_equal [], MetaWebhookService.process(waba_payload(field, value))
        end
      end

      alert = MetaAlert.last
      assert_equal field, alert.field
      assert_equal "whatsapp", alert.platform
      assert_equal value.as_json, alert.payload
      assert_not alert.summary.start_with?("Notificación"), "#{field} should get a specific summary, got: #{alert.summary}"
    end
  end

  test "template rejection reads naturally" do
    MetaWebhookService.process(waba_payload("message_template_status_update", WABA_SAMPLES["message_template_status_update"]))
    assert_equal "Plantilla «bienvenida» rechazada: INVALID_FORMAT", MetaAlert.last.summary
  end

  test "an unknown waba field still gets a generic alert" do
    assert_enqueued_with(job: TelegramMetaAlertJob) do
      MetaWebhookService.process(waba_payload("flows", { "event" => "FLOW_STATUS_CHANGE" }))
    end
    alert = MetaAlert.last
    assert_equal "flows", alert.field
    assert_includes alert.summary, "flows"
    assert_includes alert.summary, "FLOW_STATUS_CHANGE"
  end

  test "a failure recording an alert is logged, not raised" do
    MetaAlert.singleton_class.alias_method(:original_record!, :record!)
    MetaAlert.define_singleton_method(:record!) { |**| raise ActiveRecord::StatementInvalid, "boom" }
    assert_nothing_raised { MetaWebhookService.process(waba_payload("security", WABA_SAMPLES["security"])) }
  ensure
    MetaAlert.singleton_class.alias_method(:record!, :original_record!)
    MetaAlert.singleton_class.remove_method(:original_record!)
  end

  test "instagram changes are not treated as waba alerts" do
    payload = { "object" => "instagram", "entry" => [ { "id" => "1", "changes" => [ { "field" => "comments", "value" => {} } ] } ] }
    assert_no_difference -> { MetaAlert.count } do
      MetaWebhookService.process(payload)
    end
  end

  # --- WhatsApp delivery statuses ---

  test "a failed status marks the outbound message as not delivered with Meta's error" do
    message = create(:message, :outbound, external_message_id: "wamid.out1")
    errors = [ { "code" => 131049, "title" => "This message was not delivered to maintain healthy ecosystem engagement.",
                 "message" => "This message was not delivered to maintain healthy ecosystem engagement.",
                 "error_data" => { "details" => "In order to maintain a healthy ecosystem engagement, the message failed to be delivered." } } ]

    assert_no_difference -> { Message.count } do
      assert_equal [], MetaWebhookService.process(statuses_payload("wamid.out1", "failed", errors: errors))
    end

    message.reload
    assert_equal "failed", message.delivery_status
    assert_equal 131049, message.metadata.dig("delivery_error", "code")
    assert_equal "This message was not delivered to maintain healthy ecosystem engagement.", message.delivery_error_reason
  end

  test "sent, delivered and read are stored and never move back" do
    message = create(:message, :outbound, external_message_id: "wamid.out2")

    MetaWebhookService.process(statuses_payload("wamid.out2", "delivered"))
    assert_equal "delivered", message.reload.delivery_status

    MetaWebhookService.process(statuses_payload("wamid.out2", "read"))
    assert_equal "read", message.reload.delivery_status

    MetaWebhookService.process(statuses_payload("wamid.out2", "sent"))
    assert_equal "read", message.reload.delivery_status
  end

  test "statuses for unknown message ids are ignored" do
    assert_nothing_raised do
      assert_equal [], MetaWebhookService.process(statuses_payload("wamid.unknown", "failed"))
    end
    assert_no_difference -> { MetaAlert.count } do
      MetaWebhookService.process(statuses_payload("wamid.unknown", "delivered"))
    end
  end

  private

  def waba_payload(field, value)
    {
      "object" => "whatsapp_business_account",
      "entry" => [ { "id" => "WABA_ID", "time" => Time.current.to_i, "changes" => [ { "field" => field, "value" => value } ] } ]
    }
  end

  def statuses_payload(message_id, status, errors: nil)
    entry = { "id" => message_id, "status" => status, "timestamp" => Time.current.to_i.to_s, "recipient_id" => "5491155500001" }
    entry["errors"] = errors if errors
    {
      "object" => "whatsapp_business_account",
      "entry" => [ {
        "id" => "WABA_ID",
        "changes" => [ {
          "value" => {
            "messaging_product" => "whatsapp",
            "metadata" => { "phone_number_id" => "PHONE_ID" },
            "statuses" => [ entry ]
          },
          "field" => "messages"
        } ]
      } ]
    }
  end

  def whatsapp_payload(msg_type, type_data)
    {
      "object" => "whatsapp_business_account",
      "entry" => [ {
        "id" => "BIZ_ID",
        "changes" => [ {
          "value" => {
            "messaging_product" => "whatsapp",
            "metadata" => { "phone_number_id" => "PHONE_ID" },
            "contacts" => [ { "profile" => { "name" => "Juan" }, "wa_id" => "5491155500001" } ],
            "messages" => [ {
              "from" => "5491155500001",
              "id" => "wamid.#{SecureRandom.hex(8)}",
              "timestamp" => Time.current.to_i.to_s,
              "type" => msg_type,
              msg_type => type_data
            } ]
          },
          "field" => "messages"
        } ]
      } ]
    }
  end

  def instagram_payload(msg_type, type_data)
    {
      "object" => "instagram",
      "entry" => [ {
        "id" => "IG_BIZ_ID",
        "messaging" => [ {
          "sender" => { "id" => "ig_sender_001" },
          "recipient" => { "id" => "IG_BIZ_ID" },
          "timestamp" => (Time.current.to_f * 1000).to_i,
          "message" => {
            "mid" => "igmid.#{SecureRandom.hex(8)}",
            "text" => type_data["body"] || type_data["text"] || "[Message]",
            "attachments" => [ { "type" => msg_type } ]
          }
        } ]
      } ]
    }
  end

  def whatsapp_payload_with_id(msg_type, type_data, message_id)
    {
      "object" => "whatsapp_business_account",
      "entry" => [ {
        "id" => "BIZ_ID",
        "changes" => [ {
          "value" => {
            "messaging_product" => "whatsapp",
            "metadata" => { "phone_number_id" => "PHONE_ID" },
            "contacts" => [ { "profile" => { "name" => "Juan" }, "wa_id" => "5491155500001" } ],
            "messages" => [ {
              "from" => "5491155500001",
              "id" => message_id,
              "timestamp" => Time.current.to_i.to_s,
              "type" => msg_type,
              msg_type => type_data
            } ]
          },
          "field" => "messages"
        } ]
      } ]
    }
  end
end
