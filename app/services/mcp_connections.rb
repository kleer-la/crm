# The MCP connections a user has granted: one per (OAuth client, user) with at
# least one access token. Revoking one revokes every token and grant that
# client holds for that user, so a live refresh token cannot mint a new one.
class McpConnections
  Connection = Struct.new(:application, :user, :connected_at, :last_used_at, :active, keyword_init: true) do
    def id = "#{application.id}-#{user.id}"
  end

  def self.for(user)
    scope = Doorkeeper::AccessToken.includes(:application)
    scope = scope.where(resource_owner_id: user.id) unless user.admin?
    tokens = scope.order(:created_at).to_a
    users = User.where(id: tokens.map(&:resource_owner_id).uniq).index_by(&:id)

    tokens.group_by { |token| [ token.application_id, token.resource_owner_id ] }.filter_map do |(_, owner_id), group|
      next unless users[owner_id]

      Connection.new(application: group.first.application, user: users[owner_id],
                     connected_at: group.first.created_at, last_used_at: group.filter_map(&:last_used_at).max,
                     active: group.any?(&:accessible?))
    end.sort_by { |connection| [ connection.active ? 0 : 1, -(connection.last_used_at || connection.connected_at).to_i ] }
  end

  def self.revoke(application_id:, user_id:)
    now = Time.current
    Doorkeeper::AccessToken.where(application_id: application_id, resource_owner_id: user_id, revoked_at: nil)
                           .update_all(revoked_at: now)
    Doorkeeper::AccessGrant.where(application_id: application_id, resource_owner_id: user_id, revoked_at: nil)
                           .update_all(revoked_at: now)
  end
end
