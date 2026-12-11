# Admins review what suggest_mcp_improvement collected.
class McpSuggestionsTool < AuthenticatedTool
  tool_name "mcp_suggestions"
  requires_admin
  operations :list, :triage
  annotations(read_only_hint: false)

  description <<~MD
    Admins only. Suggestions recorded with suggest_mcp_improvement.
    operation=list (default): status filter (default pending; "all").
    operation=triage `id`, status (tracked | done | dismissed | pending) and
    resolution (what was done; required unless pending, which reopens).
  MD

  arguments do
    optional(:operation).filled(:string).description("list | triage")
    optional(:id).filled(:integer).description("triage: the suggestion")
    optional(:status).filled(:string).description("list: filter or 'all'; triage: new status")
    optional(:resolution).filled(:string).description("triage: what was done about it")
    optional(:limit).filled(:integer).description("list: default 25, max 100")
  end

  private

  def list(status: nil, limit: nil, **)
    scope = McpSuggestion.includes(:author, :resolved_by).order(created_at: :desc)
    scope = scope.where(status: status || "pending") unless status == "all"
    listing(:suggestions, scope, limit: limit, narrow: "status") { |s| summary(s) }
  end

  def triage(id: nil, status: nil, resolution: nil, **)
    suggestion = find!(McpSuggestion, id, noun: "suggestion")
    unless McpSuggestion::STATUSES.include?(status)
      refuse!("status: unknown value #{status.inspect}. Valid ones: #{McpSuggestion::STATUSES.join(', ')}")
    end

    suggestion.triage!(status: status, resolution: resolution, by: current_user)
    { status: "saved", suggestion: summary(suggestion) }.to_json
  end

  def summary(suggestion)
    { id: suggestion.id, status: suggestion.status, friction: suggestion.friction, goal: suggestion.goal,
      proposal: suggestion.proposal, tools: suggestion.tools, author: person(suggestion.author),
      created_at: suggestion.created_at.iso8601, resolution: suggestion.resolution,
      resolved_by: person(suggestion.resolved_by), resolved_at: suggestion.resolved_at&.iso8601 }.compact
  end
end
