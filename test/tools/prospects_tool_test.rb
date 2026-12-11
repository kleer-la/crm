require "test_helper"

class ProspectsToolTest < ActiveSupport::TestCase
  setup { @user = create(:user) }

  test "list shows active prospects by default and filters" do
    create(:prospect, company_name: "Acme")
    create(:prospect, :disqualified, company_name: "Gone")
    result = call_tool(ProspectsTool, user: @user)
    assert_equal [ "Acme" ], result["prospects"].map { |p| p["company_name"] }

    result = call_tool(ProspectsTool, user: @user, status: "all", query: "gon")
    assert_equal [ "Gone" ], result["prospects"].map { |p| p["company_name"] }
  end

  test "get includes proposals and activity" do
    prospect = create(:prospect)
    create(:proposal, linkable: prospect, title: "Discovery")
    result = call_tool(ProspectsTool, user: @user, operation: "get", id: prospect.id)
    assert_equal [ "Discovery" ], result["proposals"].map { |p| p["title"] }
    assert result["recent_activity"].any?
    assert_equal "http://localhost:3000/prospects/#{prospect.id}", result["url"]
  end

  test "create previews without saving anything, then saves on confirm" do
    args = { operation: "create", company_name: "Initech", primary_contact_name: "Bill", primary_contact_email: "bill@initech.com",
             estimated_value: 12_000 }
    assert_no_difference [ "Prospect.count", "ActivityLog.count" ] do
      result = call_tool(ProspectsTool, user: @user, **args)
      assert_equal "preview", result["status"]
      assert_equal "Initech", result.dig("prospect", "company_name")
      assert_equal "12000.00", result.dig("prospect", "estimated_value")
      assert_equal @user.id, result.dig("prospect", "responsible_consultant", "id")
    end

    result = call_tool(ProspectsTool, user: @user, **args, confirm: true)
    assert_equal "saved", result["status"]
    assert Prospect.exists?(company_name: "Initech")
  end

  test "update shows what changes" do
    prospect = create(:prospect, status: :new_prospect)
    result = call_tool(ProspectsTool, user: @user, operation: "update", id: prospect.id, status: "contacted", confirm: true)
    assert_equal [ "new_prospect", "contacted" ], result.dig("changes", "status")
    assert prospect.reload.contacted?
  end

  test "validation errors come back as errors" do
    create(:prospect, company_name: "Taken")
    result = call_tool(ProspectsTool, user: @user, operation: "create", company_name: "Taken",
                       primary_contact_name: "X", primary_contact_email: "x@y.com", confirm: true)
    assert_equal "error", result["status"]
    assert_match(/Company name/, result["errors"].join)
  end

  test "converted prospects are read-only" do
    prospect = create(:prospect, :converted)
    result = call_tool(ProspectsTool, user: @user, operation: "update", id: prospect.id, industry: "Tech", confirm: true)
    assert_includes result["errors"].first, "read-only"
  end

  test "disqualify requires a reason" do
    prospect = create(:prospect)
    result = call_tool(ProspectsTool, user: @user, operation: "disqualify", id: prospect.id)
    assert_equal "error", result["status"]

    result = call_tool(ProspectsTool, user: @user, operation: "disqualify", id: prospect.id, disqualification_reason: "No budget", confirm: true)
    assert_equal "saved", result["status"]
    assert prospect.reload.disqualified?
  end

  test "convert previews the customer and moves proposals on confirm" do
    prospect = create(:prospect)
    proposal = create(:proposal, linkable: prospect)

    assert_no_difference -> { Customer.count } do
      result = call_tool(ProspectsTool, user: @user, operation: "convert", id: prospect.id)
      assert_equal prospect.company_name, result.dig("customer", "company_name")
      assert_equal 1, result.dig("moved", "proposals")
    end
    assert prospect.reload.new_prospect?

    call_tool(ProspectsTool, user: @user, operation: "convert", id: prospect.id, confirm: true)
    assert prospect.reload.converted?
    assert_equal prospect.converted_customer, proposal.reload.linkable
  end

  test "status converted is refused outside convert" do
    prospect = create(:prospect)
    result = call_tool(ProspectsTool, user: @user, operation: "update", id: prospect.id, status: "converted")
    assert_includes result["errors"].first, "operation=convert"
  end

  test "unknown consultant is refused" do
    result = call_tool(ProspectsTool, user: @user, operation: "create", company_name: "A", primary_contact_name: "B",
                       primary_contact_email: "b@a.com", responsible_consultant_id: 0)
    assert_includes result["errors"].first, "users tool"
  end
end
