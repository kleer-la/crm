require "test_helper"

# The Streamable HTTP transport on /mcp.
class McpEndpointTest < ActionDispatch::IntegrationTest
  setup do
    @user = create(:user)
    @token = mcp_token_for(@user)
  end

  test "initialize answers with server info and the CRM instructions" do
    mcp_rpc "initialize", { protocolVersion: "2025-03-26", capabilities: {}, clientInfo: { name: "test", version: "1" } }, token: @token
    assert_response :success
    result = response.parsed_body["result"]
    assert_equal "kleer-crm", result.dig("serverInfo", "name")
    assert_includes result["instructions"], "confirm=true"
    assert_includes result["instructions"], "suggest_mcp_improvement"
  end

  test "notifications are acknowledged with 202" do
    mcp_rpc "notifications/initialized", {}, token: @token, id: nil
    assert_response :accepted
  end

  test "tools/list lists the CRM tools with annotations, within a size budget" do
    mcp_rpc "tools/list", {}, token: @token
    tools = response.parsed_body.dig("result", "tools").index_by { |tool| tool["name"] }
    assert_equal %w[activity contacts conversations customers mcp_suggestions meta_alerts oauth_clients pipeline proposals prospects search
                    suggest_mcp_improvement tasks users], tools.keys.sort
    assert_equal true, tools["pipeline"].dig("annotations", "readOnlyHint")
    assert_equal false, tools["proposals"].dig("annotations", "readOnlyHint")
    assert_equal true, tools["proposals"].dig("annotations", "destructiveHint")
    assert_operator response.body.bytesize, :<, 25_000, "tools/list is loaded into every chat: keep it lean"
    assert_no_match(/minLength/, response.body)
  end

  test "tools/call runs a tool as the token's user" do
    mcp_rpc "tools/call", { name: "users", arguments: {} }, token: @token
    result = response.parsed_body["result"]
    assert_equal false, result["isError"]
    assert_equal @user.id, JSON.parse(result.dig("content", 0, "text")).dig("me", "id")
  end

  test "admin-only tools refuse consultants" do
    mcp_rpc "tools/call", { name: "oauth_clients", arguments: {} }, token: @token
    assert_equal "Unauthorized", response.parsed_body.dig("error", "message")
  end

  test "without a token it answers 401 pointing at the metadata" do
    post "/mcp", params: { jsonrpc: "2.0", method: "tools/list", id: 1 }.to_json, headers: { "CONTENT_TYPE" => "application/json" }
    assert_response :unauthorized
    challenge = response.headers["WWW-Authenticate"]
    assert_includes challenge, 'resource_metadata="http://www.example.com/.well-known/oauth-protected-resource"'
    assert_not_includes challenge, "invalid_token"
    assert_equal "nosniff", response.headers["x-content-type-options"]
  end

  test "a stale token is told invalid_token so the client refreshes it" do
    Doorkeeper::AccessToken.by_token(@token).revoke
    mcp_rpc "tools/list", {}, token: @token
    assert_response :unauthorized
    assert_includes response.headers["WWW-Authenticate"], 'error="invalid_token"'
  end

  test "GET is not offered and DELETE ends the session" do
    get "/mcp", headers: { "HTTP_AUTHORIZATION" => "Bearer #{@token}" }
    assert_response :method_not_allowed
    delete "/mcp", headers: { "HTTP_AUTHORIZATION" => "Bearer #{@token}" }
    assert_response :success
  end

  test "answers carry the security headers" do
    mcp_rpc "tools/list", {}, token: @token
    assert_equal "DENY", response.headers["x-frame-options"]
    assert_equal "no-store", response.headers["cache-control"]
    assert_equal "no-referrer", response.headers["referrer-policy"]
  end

  test "rate limit per IP" do
    overriding(RequestRateLimit, :exceeded?, ->(*, **) { true }) do
      mcp_rpc "tools/list", {}, token: @token
    end
    assert_response :too_many_requests
    assert_equal(-32_000, response.parsed_body.dig("error", "code"))
  end

  test "an unexpected error does not leak details" do
    overriding(FastMcp.server, :handle_request, ->(*, **) { raise "secret detail" }) do
      mcp_rpc "tools/list", {}, token: @token
    end
    assert_response :internal_server_error
    assert_equal "Internal error", response.parsed_body.dig("error", "message")
    assert_not_includes response.body, "secret detail"
  end

  test "a tool exception answers with an error result, no backtrace" do
    overriding(Proposal, :find_by, ->(*, **) { raise "boom in the model" }) do
      mcp_rpc "tools/call", { name: "proposals", arguments: { operation: "get", id: 1 } }, token: @token
    end
    text = response.parsed_body.dig("result", "content", 0, "text")
    assert_includes text, "Internal error (RuntimeError)"
    assert_not_includes text, ".rb:"
  end
end
