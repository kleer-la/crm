# Per-IP limits on the public MCP surface (ported from Fugazzeta): /mcp runs in
# a middleware, out of reach of rate_limit, and /oauth/token is Doorkeeper's.
# claude.ai calls from Anthropic IPs shared by every user, so the /mcp limit
# is generous: it bounds the cost of a flood, not normal use.
module RequestRateLimit
  MCP = { to: 300, within: 1.minute }.freeze
  OAUTH_TOKEN = { to: 30, within: 1.minute }.freeze

  def self.exceeded?(scope, by, to:, within:)
    count = Rails.cache.increment("rate-limit:#{scope}:#{by}", 1, expires_in: within)
    exceeded = count.present? && count > to
    Rails.logger.warn("RateLimit: #{scope} exceeded by #{by} (#{count} in #{within.inspect})") if exceeded
    exceeded
  end
end
