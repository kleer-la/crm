# Lets Claude report friction with this server as it happens (see the server
# instructions). Not a data write, so no confirm.
class SuggestMcpImprovementTool < AuthenticatedTool
  tool_name "suggest_mcp_improvement"
  annotations(read_only_hint: false)

  description <<~MD
    Report friction with this MCP server so it gets fixed: a missing tool or
    argument, an answer that made you guess, a workaround you had to ask for.
    `friction` (what got in the way) is required; `goal` (what the user wanted),
    `proposal` (what would have helped) and `tools` (comma-separated tool names
    involved) are optional. Admins review them.
  MD

  arguments do
    required(:friction).filled(:string).description("What got in the way")
    optional(:goal).filled(:string).description("What the user was trying to do")
    optional(:proposal).filled(:string).description("What would have helped")
    optional(:tools).filled(:string).description("Tools involved, comma-separated")
  end

  def call(friction:, goal: nil, proposal: nil, tools: nil)
    suggestion = McpSuggestion.create!(friction: friction.strip, goal: goal&.strip, proposal: proposal&.strip,
                                       tools: tools&.strip, author: current_user)
    { status: "recorded", suggestion_id: suggestion.id }.to_json
  end
end
