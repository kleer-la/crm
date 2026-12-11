require "test_helper"

class Admin::McpSuggestionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = create(:user, :admin)
    @suggestion = McpSuggestion.create!(friction: "Missing filter by country", author: create(:user))
  end

  test "admins list and triage" do
    sign_in @admin
    get admin_mcp_suggestions_path
    assert_response :success
    assert_select "p", text: "Missing filter by country"

    patch admin_mcp_suggestion_path(@suggestion), params: { mcp_suggestion: { status: "tracked", resolution: "Planned" } }
    assert_redirected_to admin_mcp_suggestions_path
    assert_equal "tracked", @suggestion.reload.status
  end

  test "triage without resolution re-renders the form" do
    sign_in @admin
    patch admin_mcp_suggestion_path(@suggestion), params: { mcp_suggestion: { status: "done", resolution: "" } }
    assert_response :unprocessable_entity
  end

  test "consultants are kept out" do
    sign_in create(:user)
    get admin_mcp_suggestions_path
    assert_redirected_to root_path
  end
end
