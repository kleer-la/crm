require "test_helper"

class McpAdminToolsTest < ActiveSupport::TestCase
  setup do
    @user = create(:user)
    @admin = create(:user, :admin)
  end

  test "suggestions are recorded by anyone and triaged by admins" do
    result = call_tool(SuggestMcpImprovementTool, user: @user, friction: "  No way to list contacts of a prospect ", tools: "contacts")
    suggestion = McpSuggestion.find(result["suggestion_id"])
    assert_equal "No way to list contacts of a prospect", suggestion.friction
    assert_equal @user, suggestion.author

    assert_not mcp_tool(McpSuggestionsTool, @user).authorized?
    listed = call_tool(McpSuggestionsTool, user: @admin)
    assert_equal [ suggestion.id ], listed["suggestions"].map { |s| s["id"] }

    result = call_tool(McpSuggestionsTool, user: @admin, operation: "triage", id: suggestion.id, status: "done")
    assert_match(/Resolution/, result["errors"].join)

    call_tool(McpSuggestionsTool, user: @admin, operation: "triage", id: suggestion.id, status: "done", resolution: "Explained in description")
    assert_equal @admin, suggestion.reload.resolved_by
  end

  test "oauth_clients lists and revokes with preview" do
    token = mcp_token_for(@user)
    application = Doorkeeper::AccessToken.by_token(token).application

    listed = call_tool(OauthClientsTool, user: @admin)
    client = listed["clients"].find { |c| c["client_id"] == application.uid }
    assert_equal 1, client["tokens_active"]
    assert_equal [ @user.id ], client["connected_users"].map { |u| u["id"] }

    assert_equal "preview", call_tool(OauthClientsTool, user: @admin, operation: "revoke", client_id: application.uid)["status"]
    assert OauthAccess.valid?(token)

    call_tool(OauthClientsTool, user: @admin, operation: "revoke", client_id: application.uid, confirm: true)
    assert_not OauthAccess.valid?(token)
  end
end
