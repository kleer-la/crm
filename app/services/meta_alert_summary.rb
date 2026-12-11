# Turns a WhatsApp Business Account webhook change (field + value) into a
# severity and a one-line Spanish summary for Telegram and the admin screen.
# Shapes follow Meta's webhook reference
# (developers.facebook.com/docs/whatsapp/cloud-api/webhooks/reference/<field>);
# anything unexpected falls back to the generic text with a payload excerpt.
class MetaAlertSummary
  Result = Struct.new(:severity, :summary, keyword_init: true)

  KNOWN_FIELDS = %w[
    account_alerts account_update account_review_update phone_number_quality_update
    phone_number_name_update message_template_status_update template_category_update
    message_template_quality_update business_capability_update security
  ].freeze

  SEVERITIES = %w[critical warning info].freeze

  QUALITY_RANK = { "GREEN" => 3, "YELLOW" => 2, "RED" => 1 }.freeze
  TEMPLATE_BAD_EVENTS = %w[REJECTED DISABLED PAUSED FLAGGED LOCKED LIMIT_EXCEEDED PENDING_DELETION DELETED].freeze
  ACCOUNT_BAD_EVENTS = %w[ACCOUNT_VIOLATION ACCOUNT_RESTRICTION DISABLED_UPDATE ACCOUNT_DELETED ACCOUNT_OFFBOARDED].freeze
  EXCERPT_LENGTH = 300

  def self.for(field, value)
    new(field, value).result
  end

  def initialize(field, value)
    @field = field.to_s
    @value = value.is_a?(Hash) ? value : {}
  end

  def result
    method = "summarize_#{@field}"
    (respond_to?(method, true) && send(method)) || generic
  rescue StandardError => e
    Rails.logger.warn("[MetaAlertSummary] Could not describe #{@field}: #{e.message}")
    generic
  end

  private

  def summarize_account_alerts
    info = @value["alert_info"] || @value
    severity = { "CRITICAL" => "critical", "WARNING" => "warning" }.fetch(info["alert_severity"].to_s, "info")
    text = info["alert_description"].presence || info["alert_type"]
    return unless text

    entity = @value["entity_type"].present? ? " (#{@value["entity_type"]})" : ""
    build(severity, "alerta de cuenta#{entity}: #{text}")
  end

  def summarize_account_update
    event = @value["event"]
    return unless event

    details = []
    details << "violación: #{@value.dig("violation_info", "violation_type")}" if @value.dig("violation_info", "violation_type")
    if (ban = @value["ban_info"]).is_a?(Hash) && ban["waba_ban_state"]
      details << "bloqueo: #{ban["waba_ban_state"]}#{" desde #{ban["waba_ban_date"]}" if ban["waba_ban_date"]}"
    end
    Array(@value["restriction_info"]).each do |restriction|
      next unless restriction.is_a?(Hash)

      details << "restricción: #{restriction["restriction_type"]}#{" hasta #{restriction["expiration"]}" if restriction["expiration"]}"
    end
    severity = ACCOUNT_BAD_EVENTS.include?(event) ? "critical" : "info"
    build(severity, "actualización de la cuenta: #{event}#{" (#{details.join("; ")})" if details.any?}")
  end

  def summarize_account_review_update
    decision = @value["decision"]
    return unless decision

    severity = decision == "REJECTED" ? "critical" : (decision == "APPROVED" ? "info" : "warning")
    build(severity, "revisión de la cuenta: #{decision}")
  end

  def summarize_phone_number_quality_update
    event = @value["event"]
    quality = @value["current_quality"] || @value["quality_rating"]
    number = @value["display_phone_number"]
    limit = @value["current_limit"] || @value["max_daily_conversations_per_business"]

    text =
      case event
      when "FLAGGED" then "la calidad del número #{number} bajó#{" a #{quality}" if quality} (marcado)"
      when "UNFLAGGED" then "la calidad del número #{number} se recuperó#{" a #{quality}" if quality}"
      when "DOWNGRADE" then "bajó el límite de mensajes del número #{number}#{" de #{@value["old_limit"]}" if @value["old_limit"]} a #{limit}"
      when "UPGRADE", "THROUGHPUT_UPGRADE" then "subió la capacidad del número #{number}#{" a #{limit}" if limit}"
      when "ONBOARDING" then "número #{number} en onboarding#{" (límite #{limit})" if limit}"
      else
        return unless event || quality

        "calidad del número #{number}: #{[ event, quality, limit ].compact.join(", ")}"
      end
    severity = %w[FLAGGED DOWNGRADE].include?(event) ? "warning" : "info"
    build(severity, text.squeeze(" "))
  end

  def summarize_phone_number_name_update
    decision = @value["decision"]
    return unless decision

    name = @value["requested_verified_name"]
    reason = @value["rejection_reason"].presence
    reason = nil if reason == "NONE"
    severity = decision == "REJECTED" ? "warning" : "info"
    build(severity, "nombre visible «#{name}» del número #{@value["display_phone_number"]}: #{decision}#{": #{reason}" if reason}")
  end

  def summarize_message_template_status_update
    event = @value["event"]
    return unless event

    reason = @value.dig("rejection_info", "reason").presence || @value["reason"].presence
    reason = nil if reason == "NONE"
    extra = @value.dig("other_info", "description").presence || @value.dig("rejection_info", "recommendation").presence
    text = "Plantilla «#{template_name}» #{template_event(event)}"
    text += ": #{reason}" if reason
    text += " (#{extra})" if extra
    severity = TEMPLATE_BAD_EVENTS.include?(event) ? "warning" : "info"
    severity = "critical" if event == "DISABLED"
    build(severity, text)
  end

  def summarize_template_category_update
    new_category = @value["new_category"]
    return unless new_category

    if @value["correct_category"].present?
      when_text = @value["category_update_timestamp"] ? " el #{Time.at(@value["category_update_timestamp"].to_i).utc.to_date.iso8601}" : ""
      build("warning", "Plantilla «#{template_name}» pasará de #{new_category} a #{@value["correct_category"]}#{when_text}")
    else
      build("warning", "Plantilla «#{template_name}» cambió de categoría: #{@value["previous_category"] || "?"} → #{new_category}")
    end
  end

  def summarize_message_template_quality_update
    new_score = @value["new_quality_score"]
    return unless new_score

    previous = @value["previous_quality_score"]
    worse = QUALITY_RANK.fetch(new_score, 0) < QUALITY_RANK.fetch(previous, 0)
    severity = new_score == "RED" ? "critical" : (worse ? "warning" : "info")
    build(severity, "Plantilla «#{template_name}»: la calidad #{worse ? "bajó" : "cambió"} de #{previous || "?"} a #{new_score}")
  end

  def summarize_business_capability_update
    limits = @value.slice("max_daily_conversations_per_business", "max_daily_conversation_per_phone",
                          "max_phone_numbers_per_business", "max_phone_numbers_per_waba").compact
    return if limits.empty?

    build("info", "capacidades de la cuenta: #{limits.map { |key, val| "#{key}=#{val}" }.join(", ")}")
  end

  def summarize_security
    event = @value["event"]
    return unless event

    requester = @value["requester"].present? ? " (pedido por #{@value["requester"]})" : ""
    build("warning", "seguridad del número #{@value["display_phone_number"]}: #{event}#{requester}")
  end

  def template_name
    @value["message_template_name"] || @value["message_template_id"] || "?"
  end

  def template_event(event)
    {
      "APPROVED" => "aprobada", "REJECTED" => "rechazada", "PAUSED" => "pausada", "DISABLED" => "deshabilitada",
      "FLAGGED" => "marcada", "REINSTATED" => "reactivada", "PENDING" => "pendiente de revisión",
      "PENDING_DELETION" => "pendiente de borrado", "DELETED" => "borrada", "LOCKED" => "bloqueada",
      "IN_APPEAL" => "en apelación", "ARCHIVED" => "archivada", "UNARCHIVED" => "desarchivada",
      "LIMIT_EXCEEDED" => "excedió el límite"
    }.fetch(event, event.to_s.downcase)
  end

  def generic
    excerpt = @value.to_json.truncate(EXCERPT_LENGTH)
    severity = KNOWN_FIELDS.include?(@field) ? "warning" : "info"
    build(severity, "notificación #{@field}: #{excerpt}")
  end

  def build(severity, text)
    Result.new(severity: severity, summary: text.to_s.strip.sub(/\A\p{Ll}/, &:upcase))
  end
end
