require "test_helper"

class TelegramMetaAlertJobTest < ActiveSupport::TestCase
  setup do
    @notifications = []
    captured = @notifications
    TelegramNotifier.singleton_class.alias_method(:original_notify, :notify)
    TelegramNotifier.define_singleton_method(:notify) { |text| captured << text; true }
  end

  teardown do
    TelegramNotifier.singleton_class.alias_method(:notify, :original_notify)
    TelegramNotifier.singleton_class.remove_method(:original_notify)
  end

  test "notifies with an icon by severity, the platform, the summary and a link" do
    alert = create(:meta_alert, severity: "warning", summary: "La calidad del número bajó a YELLOW",
                                field: "phone_number_quality_update")

    TelegramMetaAlertJob.perform_now(alert)

    text = @notifications.last
    assert text.start_with?("⚠️ WhatsApp: La calidad del número bajó a YELLOW")
    assert_includes text, "/admin/meta_alerts?field=phone_number_quality_update"
  end

  test "critical alerts use a siren and the summary is escaped" do
    alert = create(:meta_alert, severity: "critical", summary: "Plantilla «<b>x</b>» deshabilitada")

    TelegramMetaAlertJob.perform_now(alert)

    text = @notifications.last
    assert text.start_with?("🚨")
    assert_includes text, "&lt;b&gt;x&lt;/b&gt;"
  end
end
