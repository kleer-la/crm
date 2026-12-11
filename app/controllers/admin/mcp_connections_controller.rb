module Admin
  # Everyone sees and revokes their own MCP connections (claude.ai, Claude
  # Desktop, Claude Code); admins see everyone's. Lives under /admin with the
  # other connection settings, but is not admin-only.
  class McpConnectionsController < ApplicationController
    def index
      @connections = McpConnections.for(current_user)
    end

    def destroy
      application_id, user_id = params[:id].to_s.split("-", 2).map(&:to_i)
      unless user_id == current_user.id || current_user.admin?
        return redirect_to admin_mcp_connections_path, alert: "You can only revoke your own connections."
      end

      McpConnections.revoke(application_id: application_id, user_id: user_id)
      redirect_to admin_mcp_connections_path, notice: "Connection revoked. The client has to authorize again to reconnect."
    end
  end
end
