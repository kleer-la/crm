require "test_helper"

class MetaAlertTest < ActiveSupport::TestCase
  test "record! describes the change and keeps the raw payload" do
    value = { "previous_quality_score" => "GREEN", "new_quality_score" => "YELLOW", "message_template_name" => "bienvenida" }
    alert = MetaAlert.record!(field: "message_template_quality_update", value: value)

    assert alert.persisted?
    assert_equal "whatsapp", alert.platform
    assert_equal "warning", alert.severity
    assert_equal "Plantilla «bienvenida»: la calidad bajó de GREEN a YELLOW", alert.summary
    assert_equal value, alert.payload
    assert alert.received_at
  end

  test "requires field and summary and a known severity" do
    alert = MetaAlert.new(severity: "panic", received_at: Time.current)
    assert_not alert.valid?
    assert alert.errors[:field].any?
    assert alert.errors[:summary].any?
    assert alert.errors[:severity].any?
  end

  test "acknowledge! records who and when, once" do
    alert = create(:meta_alert)
    admin = create(:user, :admin)
    alert.acknowledge!(by: admin)
    assert alert.acknowledged?
    assert_equal admin, alert.acknowledged_by

    first_at = alert.acknowledged_at
    alert.acknowledge!(by: create(:user, :admin))
    assert_equal admin, alert.reload.acknowledged_by
    assert_equal first_at.to_i, alert.acknowledged_at.to_i
  end

  test "scopes: newest first and unacknowledged" do
    old = create(:meta_alert, received_at: 2.days.ago)
    recent = create(:meta_alert, received_at: 1.hour.ago)
    done = create(:meta_alert, :acknowledged, received_at: 1.day.ago)

    assert_equal [ recent, done, old ], MetaAlert.newest_first.to_a
    assert_equal [ recent, old ].sort, MetaAlert.unacknowledged.to_a.sort
  end
end
