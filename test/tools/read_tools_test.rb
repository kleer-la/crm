require "test_helper"

class ReadToolsTest < ActiveSupport::TestCase
  setup { @user = create(:user, name: "Zoe Consultant") }

  test "users lists assignable consultants and who I am" do
    create(:user, :pending, name: "Waiting")
    create(:user, :deactivated, name: "Gone")
    result = call_tool(UsersTool, user: @user, query: "zoe")
    assert_equal @user.id, result.dig("me", "id")
    assert_equal [ "Zoe Consultant" ], result["users"].map { |u| u["name"] }
  end

  test "search finds companies, contacts and proposals" do
    customer = create(:customer, company_name: "Umbrella Corp")
    create(:contact, customer: customer, name: "Alice Umbrella", email: "alice@umbrella.com")
    create(:prospect, company_name: "Umbrella Labs")
    create(:proposal, linkable: customer, title: "Umbrella training")

    result = call_tool(SearchTool, user: @user, query: "umbrella")
    assert_equal [ "Umbrella Corp" ], result["customers"].map { |c| c["name"] }
    assert_equal [ "Umbrella Labs" ], result["prospects"].map { |p| p["name"] }
    assert_includes result["contacts"].map { |c| c["name"] }, "Alice Umbrella"
    assert_equal [ "Umbrella training" ], result["proposals"].map { |p| p["name"] }
  end

  test "pipeline summarises value and attention lists" do
    create(:proposal, :sent, estimated_value: 1000, responsible_consultant: @user)
    create(:proposal, estimated_value: 500)
    create(:task, :overdue, assigned_to: @user)

    result = call_tool(PipelineTool, user: @user)
    assert_equal "1500.00", result["open_pipeline_value"]
    assert_equal({ "draft" => 1, "sent" => 1 }, result["open_proposals_by_status"])
    assert_equal 1, result.dig("overdue_tasks", "total")

    mine = call_tool(PipelineTool, user: @user, consultant_id: @user.id)
    assert_equal "1000.00", mine["open_pipeline_value"]
  end
end
