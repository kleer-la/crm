class ProspectsController < ApplicationController
  include Sortable

  before_action :set_prospect, only: [ :show, :edit, :update, :destroy, :disqualify, :convert ]
  before_action :ensure_not_converted, only: [ :edit, :update, :destroy, :disqualify ]
  before_action :set_source_conversation, only: [ :new, :create ]

  SORT_FIELDS = %i[company_name status source estimated_value date_added last_activity_date].freeze

  def index
    @prospects = Prospect.includes(:responsible_consultant)
    @prospects = apply_filters(@prospects)
    @prospects = apply_sort(@prospects, allowed_fields: SORT_FIELDS, default_field: :date_added)
    @prospects = @prospects.page(params[:page]) if @prospects.respond_to?(:page)
  end

  def show
  end

  def new
    @prospect = Prospect.new(date_added: Date.current, last_activity_date: Date.current, status: :new_prospect)
    if @conversation
      @prospect.assign_attributes(@conversation.prospect_prefill)
      @prospect.responsible_consultant_id = @conversation.assigned_user_id || current_user.id
    end
  end

  def create
    @prospect = Prospect.new(prospect_params)
    @prospect.date_added ||= Date.current
    @prospect.last_activity_date ||= Date.current

    if @prospect.save && @conversation
      # Started from "New proposal" on a conversation: link it and continue to the proposal.
      @conversation.update!(linkable: @prospect) unless @conversation.linkable
      redirect_to new_proposal_path(linkable_type: "Prospect", linkable_id: @prospect.id, conversation_id: @conversation.id),
                  notice: "Prospect created and linked to the conversation. Now fill in the proposal."
    elsif @prospect.persisted?
      redirect_to @prospect, notice: "Prospect was successfully created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @prospect.update(prospect_params)
      redirect_to @prospect, notice: "Prospect was successfully updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    if @prospect.destroy
      redirect_to prospects_path, notice: "Prospect was successfully deleted."
    else
      redirect_to @prospect, alert: "Cannot delete prospect with associated proposals or tasks."
    end
  end

  def disqualify
    if params[:prospect][:disqualification_reason].blank?
      redirect_to @prospect, alert: "Disqualification reason is required."
      return
    end

    @prospect.update!(
      status: :disqualified,
      disqualification_reason: params[:prospect][:disqualification_reason]
    )
    redirect_to @prospect, notice: "Prospect has been disqualified."
  rescue ActiveRecord::RecordInvalid
    redirect_to @prospect, alert: @prospect.errors.full_messages.to_sentence
  end

  def convert
    service = ConvertProspectService.new(@prospect, current_user)
    customer = service.call

    redirect_to customer, notice: "Prospect converted to customer successfully."
  rescue ConvertProspectService::ConversionError => e
    redirect_to @prospect, alert: e.message
  end

  private

  def set_prospect
    @prospect = Prospect.find(params[:id])
  end

  def ensure_not_converted
    if @prospect.read_only?
      redirect_to @prospect, alert: "This prospect has been converted and is read-only."
    end
  end

  def set_source_conversation
    @conversation = Conversation.find_by(id: params[:conversation_id]) if params[:conversation_id].present?
  end

  def prospect_params
    params.require(:prospect).permit(
      :company_name, :primary_contact_name, :primary_contact_email,
      :primary_contact_phone, :industry, :country, :source, :status,
      :estimated_value, :responsible_consultant_id,
      :date_added, :last_activity_date,
      collaborating_consultant_ids: []
    )
  end

  def apply_filters(scope)
    scope = scope.where(status: params[:status]) if params[:status].present?
    scope = scope.where(source: params[:source]) if params[:source].present?
    scope = scope.where(responsible_consultant_id: params[:consultant_id]) if params[:consultant_id].present?
    scope = scope.where(industry: params[:industry]) if params[:industry].present?
    scope = scope.where("company_name ILIKE ?", "%#{params[:search]}%") if params[:search].present?
    scope
  end
end
