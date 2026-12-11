module Admin
  # WhatsApp Business Account notifications received from Meta.
  class MetaAlertsController < BaseController
    def index
      @fields = MetaAlert.distinct.order(:field).pluck(:field)
      @field = params[:field].presence_in(@fields)
      @alerts = MetaAlert.includes(:acknowledged_by).newest_first.limit(200)
      @alerts = @alerts.where(field: @field) if @field
      @unacknowledged_count = MetaAlert.unacknowledged.count
    end

    def acknowledge
      MetaAlert.find(params[:id]).acknowledge!(by: current_user)
      redirect_to admin_meta_alerts_path(field: params[:field].presence), notice: "Alert acknowledged."
    end
  end
end
