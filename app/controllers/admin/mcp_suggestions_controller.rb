module Admin
  # Triage of what Claude reported with suggest_mcp_improvement.
  class McpSuggestionsController < BaseController
    before_action :set_suggestion, only: [ :edit, :update ]

    def index
      @status = McpSuggestion::STATUSES.include?(params[:status]) ? params[:status] : "pending"
      @suggestions = McpSuggestion.where(status: @status).includes(:author, :resolved_by).order(created_at: :desc)
      @counts = McpSuggestion.group(:status).count
    end

    def edit
    end

    def update
      @suggestion.triage!(status: params.dig(:mcp_suggestion, :status), resolution: params.dig(:mcp_suggestion, :resolution),
                          by: current_user)
      redirect_to admin_mcp_suggestions_path, notice: "Suggestion updated."
    rescue ActiveRecord::RecordInvalid
      render :edit, status: :unprocessable_entity
    end

    private

    def set_suggestion
      @suggestion = McpSuggestion.find(params[:id])
    end
  end
end
