# Calling MCP tools in tests the way the server does: a real Doorkeeper token
# in the Authorization header, the tool's authorize blocks, then the call.
module McpTestHelper
  def mcp_token_for(user, expires_in: 1.day, scopes: "mcp")
    application = Doorkeeper::Application.create!(name: "Claude", redirect_uri: "https://claude.ai/api/mcp/auth_callback",
                                                  scopes: "mcp", confidential: false)
    Doorkeeper::AccessToken.create!(application: application, resource_owner_id: user.id, scopes: scopes,
                                    expires_in: expires_in, use_refresh_token: true).plaintext_token
  end

  def mcp_tool(klass, user)
    klass.new(headers: { "authorization" => "Bearer #{mcp_token_for(user)}" })
  end

  # Parsed JSON answer; fails the test if the tool would answer "Unauthorized".
  def call_tool(klass, user:, **args)
    tool = mcp_tool(klass, user)
    assert tool.authorized?(**args), "#{klass.tool_name} refused #{user.role} #{user.name}"
    JSON.parse(tool.call_with_schema_validation!(**args).first)
  end

  # A JSON-RPC message to /mcp.
  def mcp_rpc(method, params = {}, token:, id: 1)
    body = { jsonrpc: "2.0", method: method, params: params }
    body[:id] = id if id
    post "/mcp", params: body.to_json, headers: { "CONTENT_TYPE" => "application/json",
                                                  "HTTP_ACCEPT" => "application/json, text/event-stream",
                                                  "HTTP_AUTHORIZATION" => "Bearer #{token}" }
  end

  # Replaces a method on one object for the block (the suite has no mocking
  # library; Minitest 6 dropped #stub).
  def overriding(object, method_name, implementation)
    original = object.method(method_name)
    object.define_singleton_method(method_name, &implementation)
    yield
  ensure
    object.singleton_class.send(:remove_method, method_name)
    object.define_singleton_method(method_name, original) unless object.respond_to?(method_name)
  end
end
