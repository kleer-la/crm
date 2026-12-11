# Resolves the CRM user behind an MCP bearer token (Keventer's rules, #242):
# a live, unrevoked token with exactly the `mcp` scope, owned by a user who is
# still active and not pending. Deactivating someone cuts their connections off
# at the next request, without revoking anything.
module OauthAccess
  SCOPE = "mcp".freeze

  # A valid use revokes the refresh token this one came from, as Doorkeeper's
  # own authenticate does: until then both work, so a refresh never races a
  # request still carrying the old token.
  def self.authenticate(plain_token)
    token = access_token(plain_token)
    return unless token&.accessible? && token.scopes.to_a == [ SCOPE ]

    user = User.find_by(id: token.resource_owner_id)
    return unless user&.active? && !user.pending?

    token.revoke_previous_refresh_token!
    touch_last_used(token)
    user
  end

  def self.valid?(plain_token) = authenticate(plain_token).present?

  def self.access_token(plain_token)
    return if plain_token.blank?

    Doorkeeper::AccessToken.by_token(plain_token)
  end

  # For the MCP connections page; at most once a minute per token.
  def self.touch_last_used(token)
    return if token.last_used_at && token.last_used_at > 1.minute.ago

    token.update_column(:last_used_at, Time.current)
  end
  private_class_method :access_token, :touch_last_used
end
