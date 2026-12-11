# MCP transport for /mcp: every request must carry an OAuth 2.1 access token
# issued by Doorkeeper (see OauthAccess). Without one it answers 401 with a
# WWW-Authenticate header pointing at the protected-resource metadata, which is
# what makes the client start the OAuth flow.
#
# Ported from Keventer (Streamable HTTP, instructions, #242 invalid_token) with
# Fugazzeta's hardening (security headers, per-IP rate limit, 500 guard).
#
# Not autoloadable (lib/middleware is outside autoload_lib): the initializer
# requires it, because middlewares are referenced at boot.
class McpTokenTransport < FastMcp::Transports::AuthenticatedRackTransport
  # /mcp answers, the 401 and the 429 included, carry the same security
  # headers the rest of the app sends.
  module SecurityHeaders
    HEADERS = { "x-content-type-options" => "nosniff", "x-frame-options" => "DENY",
                "referrer-policy" => "no-referrer", "cache-control" => "no-store" }.freeze

    def handle_mcp_request(request, env)
      status, headers, body = super
      [ status, HEADERS.merge(headers), body ]
    end
  end

  # Per-IP limit (RequestRateLimit::MCP). Prepended before SecurityHeaders so
  # the 429 carries them too.
  module RateLimit
    def handle_mcp_request(request, env)
      ip = ActionDispatch::Request.new(env).remote_ip
      return super unless RequestRateLimit.exceeded?("mcp", ip, **RequestRateLimit::MCP)

      [ 429, { "Content-Type" => "application/json", "Retry-After" => RequestRateLimit::MCP[:within].to_i.to_s },
        [ JSON.generate(jsonrpc: "2.0", id: nil, error: { code: -32_000, message: "Rate limit exceeded" }) ] ]
    end
  end
  prepend RateLimit
  prepend SecurityHeaders

  # Streamable HTTP (MCP 2025-03-26) on top of the SSE transport fast-mcp 1.6
  # ships: claude.ai / Claude Desktop / Claude Code POST JSON-RPC straight to
  # /mcp. The server is stateless (JSON in, JSON out); GET (a server-initiated
  # stream) is not offered — 405, allowed by the spec — and DELETE (end of
  # session) answers 200.
  def handle_mcp_request(request, env)
    subpath = request.path[@path_prefix.length..].to_s
    return super unless [ "", "/" ].include?(subpath)

    token = request.get_header("HTTP_AUTHORIZATION").to_s.delete_prefix("Bearer ")
    return unauthorized_response(request) unless valid_token?(token)
    return [ 200, { "Content-Type" => "application/json" }, [] ] if request.delete?
    return method_not_allowed_response unless request.post?

    handle_streamable_post(request, get_server_for_request(request, env))
  end

  # fast-mcp writes responses through send_message (an SSE broadcast); over
  # plain HTTP they are captured per thread and returned as the body instead.
  # No response at all (a notification) means 202. fast-mcp 1.6 does not send
  # initialize.instructions: they are added here.
  def send_message(message)
    message = with_server_instructions(message)
    capture = Thread.current[:mcp_http_capture]
    return capture << (message.is_a?(String) ? message : JSON.generate(message)) if capture

    super
  end

  private

  def handle_streamable_post(request, server)
    Thread.current[:mcp_http_capture] = []
    body = request.body.read
    headers = request.env.select { |k, _v| k.start_with?("HTTP_") }
                         .transform_keys { |k| k.delete_prefix("HTTP_").downcase.tr("_", "-") }
    server.transport = self
    server.handle_request(body, headers: headers)
    responses = Thread.current[:mcp_http_capture]
    return [ 202, { "Content-Type" => "application/json" }, [] ] if responses.empty?

    [ 200, { "Content-Type" => "application/json" }, [ responses.first ] ]
  rescue JSON::ParserError => e
    handle_parse_error(e)
  rescue StandardError => e
    Rails.logger.error("MCP: #{e.class}: #{e.message}")
    Rails.error.report(e, handled: true, source: "mcp")
    [ 500, { "Content-Type" => "application/json" },
      [ JSON.generate(jsonrpc: "2.0", id: nil, error: { code: -32_603, message: "Internal error" }) ] ]
  ensure
    Thread.current[:mcp_http_capture] = nil
  end

  # The base class turns authentication off entirely when auth_token is nil.
  # Here a token is always required, so the server is never left open.
  def auth_enabled?
    true
  end

  def valid_token?(token)
    OauthAccess.valid?(token)
  end

  # RFC 6750 §3.1: with a token that is expired, revoked or unknown, say
  # invalid_token so the client refreshes it; without one, only point at the
  # metadata, which starts a login (Keventer #242).
  def unauthorized_response(request)
    status, headers, body = super
    challenge = %(Bearer resource_metadata="#{request.base_url}/.well-known/oauth-protected-resource")
    if request.get_header("HTTP_AUTHORIZATION").to_s.match?(/\ABearer \S/i)
      challenge += ', error="invalid_token", error_description="The access token is expired, revoked or unknown"'
    end
    [ status, headers.merge("WWW-Authenticate" => challenge), body ]
  end

  # The initialize response is the one whose result carries serverInfo; it is
  # the only message that gets instructions. Keys may be symbols or strings
  # depending on whether fast-mcp already serialized the message.
  def with_server_instructions(message)
    obj = message.is_a?(String) ? JSON.parse(message) : message
    result = obj.is_a?(Hash) ? (obj[:result] || obj["result"]) : nil
    return message unless result.is_a?(Hash) && (result[:serverInfo] || result["serverInfo"])

    key = result.keys.first.is_a?(Symbol) ? :instructions : "instructions"
    result[key] ||= McpServerInstructions::TEXT
    message.is_a?(String) ? JSON.generate(obj) : obj
  end
end
