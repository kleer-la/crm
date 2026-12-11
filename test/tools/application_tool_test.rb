require "test_helper"

class ApplicationToolTest < ActiveSupport::TestCase
  setup { @user = create(:user) }

  test "unknown operation lists the valid ones" do
    result = call_tool(ProspectsTool, user: @user, operation: "archive")
    assert_equal "error", result["status"]
    assert_includes result["errors"].first, "list, get, create, update, disqualify, convert"
  end

  test "unknown argument lists the real ones" do
    result = call_tool(TasksTool, user: @user, operation: "list", colour: "red")
    assert_includes result["errors"].first, 'Unknown argument "colour"'
    assert_includes result["errors"].first, "assigned_to_id"
  end

  test "tools refuse a request without a user" do
    tool = TasksTool.new(headers: { "authorization" => "Bearer nope" })
    assert_not tool.authorized?
  end

  test "admin-only tools refuse consultants and accept admins" do
    assert_not mcp_tool(OauthClientsTool, @user).authorized?
    assert mcp_tool(OauthClientsTool, create(:user, :admin)).authorized?
  end

  test "annotations default to read-only and tools override them" do
    assert_equal true, PipelineTool.annotations[:read_only_hint]
    assert_equal false, TasksTool.annotations[:read_only_hint]
    assert_equal true, TasksTool.annotations[:destructive_hint]
  end

  test "listings say when they are truncated" do
    create_list(:task, 3, assigned_to: @user)
    result = call_tool(TasksTool, user: @user, limit: 2)
    assert_equal 2, result["returned"]
    assert_equal 3, result["total"]
    assert result["truncated"]
    assert_includes result["note"], "Narrow with"
  end
end
