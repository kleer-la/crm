# Admins audit and remove the OAuth clients that registered themselves (DCR).
class OauthClientsTool < AuthenticatedTool
  tool_name "oauth_clients"
  requires_admin
  operations :list, :revoke
  annotations(read_only_hint: false, destructive_hint: true)

  description <<~MD
    Admins only. OAuth clients registered to use this MCP server (claude.ai,
    Claude Desktop, Claude Code...).
    operation=list (default): each client with its redirect URIs, tokens issued
    and active, users connected, last use, and never_used.
    operation=revoke `client_id` (the uid from list): deletes the client and all
    its tokens; everyone connected through it must reconnect. Preview unless
    confirm=true.
  MD

  arguments do
    optional(:operation).filled(:string).description("list | revoke")
    optional(:client_id).filled(:string).description("revoke: the client's uid")
    instance_exec(&AuthenticatedTool::CONFIRM)
  end

  private

  def list(**)
    clients = Doorkeeper::Application.order(created_at: :desc).map { |application| summary(application) }
    { returned: clients.size, total: clients.size, clients: clients }.to_json
  end

  def revoke(client_id: nil, confirm: false, **)
    application = Doorkeeper::Application.find_by(uid: client_id) || refuse!("No OAuth client with client_id #{client_id.inspect}")
    client = summary(application)
    return { status: "preview", client: client, note: "Nothing was deleted. Call again with confirm=true." }.to_json unless confirm

    application.destroy!
    { status: "deleted", client: client }.to_json
  end

  def summary(application)
    tokens = Doorkeeper::AccessToken.where(application_id: application.id)
    active = tokens.where(revoked_at: nil).select(&:accessible?)
    users = User.where(id: active.map(&:resource_owner_id).uniq).order(:name)
    { client_id: application.uid, name: application.name, created_at: application.created_at.iso8601,
      redirect_uris: application.redirect_uri.split, tokens_issued: tokens.count, tokens_active: active.size,
      connected_users: users.map { |user| person(user) }, last_used_at: tokens.maximum(:last_used_at)&.iso8601,
      never_used: tokens.none? }
  end
end
