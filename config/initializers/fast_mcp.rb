# Remote MCP server on /mcp (same stack as Keventer and Fugazzeta): fast-mcp
# tools in app/tools behind McpTokenTransport, which authenticates every
# request with a Doorkeeper access token. Equivalent to
# FastMcp.mount_in_rails(..., authenticate: true), except mount_in_rails cannot
# be given our own transport subclass. See docs/mcp.md.
require "fast_mcp"
require Rails.root.join("lib/middleware/mcp_token_transport")

FastMcp.server = FastMcp::Server.new(name: "kleer-crm", version: "1.0.0", logger: Rails.logger)

Rails.application.config.after_initialize do
  # Tools are discovered through ApplicationTool.descendants, which is only
  # populated once the classes are loaded: force it, since eager loading is
  # off in development and test. The base classes are not tools.
  Rails.autoloaders.main.eager_load_dir(Rails.root.join("app/tools"))
  FastMcp.server.register_tools(*(ApplicationTool.descendants - [ AuthenticatedTool ]))
end

FastMcp.server.transport_klass = McpTokenTransport

# Placed before the session and cookie middlewares: MCP requests carry a bearer
# token and never touch the session.
Rails.application.config.middleware.insert_before(
  ActionDispatch::Cookies,
  McpTokenTransport,
  FastMcp.server,
  path_prefix: "/mcp",
  messages_route: "messages",
  sse_route: "sse",
  localhost_only: false,
  allowed_origins: FastMcp.default_rails_allowed_origins(Rails.application),
  logger: Rails.logger
)
