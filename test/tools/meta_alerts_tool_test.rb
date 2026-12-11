require "test_helper"

class MetaAlertsToolTest < ActiveSupport::TestCase
  setup do
    @admin = create(:user, :admin)
    @quality = create(:meta_alert, field: "phone_number_quality_update", received_at: 2.hours.ago)
    @template = create(:meta_alert, field: "message_template_status_update", received_at: 1.hour.ago)
    @done = create(:meta_alert, :acknowledged, received_at: 1.minute.ago)
  end

  test "admins only" do
    assert_not mcp_tool(MetaAlertsTool, create(:user)).authorized?
    assert mcp_tool(MetaAlertsTool, @admin).authorized?
  end

  test "list shows unacknowledged alerts newest first, filtered by field, or all" do
    listed = call_tool(MetaAlertsTool, user: @admin)
    assert_equal [ @template.id, @quality.id ], listed["alerts"].map { |a| a["id"] }
    assert_equal 2, listed["total"]
    assert_equal "phone_number_quality_update", listed["alerts"].last["field"]
    assert listed["alerts"].first["summary"].present?

    filtered = call_tool(MetaAlertsTool, user: @admin, field: "phone_number_quality_update")
    assert_equal [ @quality.id ], filtered["alerts"].map { |a| a["id"] }

    everything = call_tool(MetaAlertsTool, user: @admin, all: true)
    assert_equal [ @done.id, @template.id, @quality.id ], everything["alerts"].map { |a| a["id"] }
  end

  test "acknowledge previews, then saves with confirm" do
    preview = call_tool(MetaAlertsTool, user: @admin, operation: "acknowledge", id: @quality.id)
    assert_equal "preview", preview["status"]
    assert preview.dig("meta_alert", "acknowledged_at")
    assert_not @quality.reload.acknowledged?

    saved = call_tool(MetaAlertsTool, user: @admin, operation: "acknowledge", id: @quality.id, confirm: true)
    assert_equal "saved", saved["status"]
    assert_equal @admin, @quality.reload.acknowledged_by
  end

  test "acknowledge refuses an already acknowledged or missing alert" do
    result = call_tool(MetaAlertsTool, user: @admin, operation: "acknowledge", id: @done.id, confirm: true)
    assert_equal "error", result["status"]
    assert_match(/already acknowledged/, result["errors"].join)

    missing = call_tool(MetaAlertsTool, user: @admin, operation: "acknowledge", id: 0)
    assert_equal "error", missing["status"]
  end
end
