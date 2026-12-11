require "test_helper"

class MetaAlertSummaryTest < ActiveSupport::TestCase
  def describe(field, value) = MetaAlertSummary.for(field, value)

  test "account_alerts uses Meta's severity and description" do
    result = describe("account_alerts", {
      "entity_type" => "PHONE_NUMBER", "entity_id" => "123",
      "alert_info" => { "alert_severity" => "CRITICAL", "alert_status" => "ACTIVE", "alert_type" => "OBA_REJECTED",
                        "alert_description" => "Your request for an Official Business Account was rejected." }
    })
    assert_equal "critical", result.severity
    assert_equal "Alerta de cuenta (PHONE_NUMBER): Your request for an Official Business Account was rejected.", result.summary
  end

  test "account_update names the event and the restriction" do
    result = describe("account_update", {
      "phone_number" => "+54 11 5555", "event" => "ACCOUNT_RESTRICTION",
      "restriction_info" => [ { "restriction_type" => "RESTRICTED_BIZ_INITIATED_MESSAGING", "expiration" => 1_700_000_000 } ]
    })
    assert_equal "critical", result.severity
    assert_includes result.summary, "ACCOUNT_RESTRICTION"
    assert_includes result.summary, "RESTRICTED_BIZ_INITIATED_MESSAGING"
  end

  test "account_review_update rejected is critical" do
    result = describe("account_review_update", { "decision" => "REJECTED" })
    assert_equal "critical", result.severity
    assert_equal "Revisión de la cuenta: REJECTED", result.summary
  end

  test "phone_number_quality_update flagged reports the drop" do
    result = describe("phone_number_quality_update", {
      "display_phone_number" => "5491155500000", "event" => "FLAGGED", "current_limit" => "TIER_1K", "current_quality" => "YELLOW"
    })
    assert_equal "warning", result.severity
    assert_equal "La calidad del número 5491155500000 bajó a YELLOW (marcado)", result.summary
  end

  test "phone_number_quality_update downgrade reports the limits" do
    result = describe("phone_number_quality_update", {
      "display_phone_number" => "5491155500000", "event" => "DOWNGRADE", "old_limit" => "TIER_10K", "current_limit" => "TIER_2K"
    })
    assert_equal "warning", result.severity
    assert_includes result.summary, "de TIER_10K a TIER_2K"
  end

  test "phone_number_name_update rejected includes the reason" do
    result = describe("phone_number_name_update", {
      "display_phone_number" => "5491155500000", "decision" => "REJECTED",
      "requested_verified_name" => "Kleer", "rejection_reason" => "NAME_FORMAT_UNACCEPTABLE"
    })
    assert_equal "warning", result.severity
    assert_includes result.summary, "«Kleer»"
    assert_includes result.summary, "REJECTED: NAME_FORMAT_UNACCEPTABLE"
  end

  test "message_template_status_update rejected says why" do
    result = describe("message_template_status_update", {
      "event" => "REJECTED", "message_template_id" => 1, "message_template_name" => "bienvenida",
      "message_template_language" => "es", "reason" => "PROMOTIONAL"
    })
    assert_equal "warning", result.severity
    assert_equal "Plantilla «bienvenida» rechazada: PROMOTIONAL", result.summary
  end

  test "message_template_status_update approved is info and drops reason NONE" do
    result = describe("message_template_status_update", {
      "event" => "APPROVED", "message_template_name" => "bienvenida", "reason" => "NONE"
    })
    assert_equal "info", result.severity
    assert_equal "Plantilla «bienvenida» aprobada", result.summary
  end

  test "template_category_update completed and impending" do
    done = describe("template_category_update", {
      "message_template_name" => "aviso", "previous_category" => "UTILITY", "new_category" => "MARKETING"
    })
    assert_equal "Plantilla «aviso» cambió de categoría: UTILITY → MARKETING", done.summary

    upcoming = describe("template_category_update", {
      "message_template_name" => "aviso", "new_category" => "UTILITY", "correct_category" => "MARKETING",
      "category_update_timestamp" => Time.utc(2027, 1, 15).to_i
    })
    assert_equal "Plantilla «aviso» pasará de UTILITY a MARKETING el 2027-01-15", upcoming.summary
  end

  test "message_template_quality_update to RED is critical" do
    result = describe("message_template_quality_update", {
      "previous_quality_score" => "YELLOW", "new_quality_score" => "RED", "message_template_name" => "bienvenida"
    })
    assert_equal "critical", result.severity
    assert_equal "Plantilla «bienvenida»: la calidad bajó de YELLOW a RED", result.summary
  end

  test "business_capability_update lists the limits" do
    result = describe("business_capability_update", {
      "max_daily_conversations_per_business" => "TIER_10K", "max_phone_numbers_per_waba" => 25
    })
    assert_equal "info", result.severity
    assert_includes result.summary, "max_daily_conversations_per_business=TIER_10K"
    assert_includes result.summary, "max_phone_numbers_per_waba=25"
  end

  test "security names the event and requester" do
    result = describe("security", { "display_phone_number" => "5491155500000", "event" => "PIN_RESET_REQUEST", "requester" => "42" })
    assert_equal "warning", result.severity
    assert_equal "Seguridad del número 5491155500000: PIN_RESET_REQUEST (pedido por 42)", result.summary
  end

  test "unknown field gets a generic summary with a payload excerpt" do
    result = describe("flows", { "event" => "FLOW_STATUS_CHANGE", "flow_id" => "99" })
    assert_equal "info", result.severity
    assert_equal 'Notificación flows: {"event":"FLOW_STATUS_CHANGE","flow_id":"99"}', result.summary
  end

  test "known field with an unexpected shape falls back to the generic text" do
    result = describe("message_template_status_update", { "something" => "else" * 200 })
    assert_equal "warning", result.severity
    assert result.summary.start_with?("Notificación message_template_status_update: {")
    assert_operator result.summary.length, :<, 400
  end
end
