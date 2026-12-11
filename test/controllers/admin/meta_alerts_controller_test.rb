require "test_helper"

class Admin::MetaAlertsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = create(:user, :admin)
    @quality = create(:meta_alert, field: "phone_number_quality_update", summary: "La calidad del número bajó",
                                   received_at: 1.hour.ago)
    @template = create(:meta_alert, field: "message_template_status_update", summary: "Plantilla «x» rechazada: PROMOTIONAL",
                                    received_at: 1.minute.ago)
  end

  test "admins see alerts newest first" do
    sign_in @admin
    get admin_meta_alerts_path
    assert_response :success
    summaries = css_select("p.font-medium").map { |node| node.text.strip }
    assert_equal [ "Plantilla «x» rechazada: PROMOTIONAL", "La calidad del número bajó" ], summaries
  end

  test "filters by field" do
    sign_in @admin
    get admin_meta_alerts_path(field: "phone_number_quality_update")
    assert_response :success
    assert_includes response.body, "La calidad del número bajó"
    assert_not_includes response.body, "Plantilla «x» rechazada"
  end

  test "acknowledge records who and keeps the filter" do
    sign_in @admin
    patch acknowledge_admin_meta_alert_path(@quality, field: "phone_number_quality_update")
    assert_redirected_to admin_meta_alerts_path(field: "phone_number_quality_update")
    assert @quality.reload.acknowledged?
    assert_equal @admin, @quality.acknowledged_by
  end

  test "consultants are kept out" do
    sign_in create(:user)
    get admin_meta_alerts_path
    assert_redirected_to root_path

    patch acknowledge_admin_meta_alert_path(@quality)
    assert_redirected_to root_path
    assert_not @quality.reload.acknowledged?
  end
end
