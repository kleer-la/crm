require "test_helper"

class Admin::McpConnectionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = create(:user)
    @other = create(:user, name: "Other Person")
    @token = mcp_token_for(@user)
    @other_token = mcp_token_for(@other)
    @application = Doorkeeper::AccessToken.by_token(@token).application
  end

  test "consultants see only their own connections" do
    sign_in @user
    get admin_mcp_connections_path
    assert_response :success
    assert_select "td", text: "Other Person", count: 0
    assert_select "button", text: "Revoke", count: 1
  end

  test "admins see everyone's" do
    sign_in create(:user, :admin)
    get admin_mcp_connections_path
    assert_select "td", text: "Other Person"
  end

  test "revoking cuts every token of that client for that user" do
    sign_in @user
    delete admin_mcp_connection_path("#{@application.id}-#{@user.id}")
    assert_redirected_to admin_mcp_connections_path
    assert_not OauthAccess.valid?(@token)
    assert OauthAccess.valid?(@other_token)
  end

  test "consultants cannot revoke someone else's connection" do
    other_application = Doorkeeper::AccessToken.by_token(@other_token).application
    sign_in @user
    delete admin_mcp_connection_path("#{other_application.id}-#{@other.id}")
    assert OauthAccess.valid?(@other_token)
  end
end
