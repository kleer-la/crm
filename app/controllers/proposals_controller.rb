class ProposalsController < ApplicationController
  include Sortable

  before_action :set_proposal, only: [ :show, :edit, :update, :destroy, :mark_won, :mark_lost, :mark_no_response, :claim, :archive_document ]

  before_action :set_source_conversation, only: [ :new, :create ]
  before_action :set_source_proposal, only: [ :new, :create ]

  SORT_FIELDS = %i[title status estimated_value date_asked date_sent expected_close_date actual_close_date].freeze

  def index
    @proposals = Proposal.preload(:linkable).includes(:responsible_consultant)
    @proposals = apply_filters(@proposals)
    @proposals = apply_sort(@proposals, allowed_fields: SORT_FIELDS, default_field: :created_at)
  end

  def show
    @document_versions = @proposal.document_versions.order(archived_at: :desc)
  end

  def new
    if @source_proposal
      @proposal = @source_proposal.duplicate(responsible: current_user)
      return
    end

    @proposal = Proposal.new(status: :draft)
    @proposal.linkable_type = params[:linkable_type] if params[:linkable_type].present?
    @proposal.linkable_id = params[:linkable_id] if params[:linkable_id].present?
    @proposal.responsible_consultant_id = @conversation.assigned_user_id || current_user.id if @conversation
  end

  # Fragment for the proposal form: the selected client's other proposals and their
  # value range. The form swaps it in when the linked company changes.
  def client_context
    linkable_class = { "Prospect" => Prospect, "Customer" => Customer }[params[:linkable_type]]
    linkable = linkable_class&.find_by(id: params[:linkable_id])
    render partial: "proposals/client_context", locals: { linkable: linkable, exclude_id: params[:exclude_id] }
  end

  def create
    @proposal = Proposal.new(proposal_params)
    @proposal.conversation = @conversation

    if @proposal.save
      if @source_proposal
        @proposal.log_system_event("Duplicated from proposal: #{@source_proposal.title}", user: current_user)
      end
      if @conversation
        @proposal.log_system_event("Created from #{@conversation.platform.capitalize} conversation with #{@conversation.display_name}", user: current_user)
      end
      redirect_to @proposal, notice: "Proposal was successfully created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @proposal.update(proposal_params)
      redirect_to @proposal, notice: "Proposal was successfully updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    unless @proposal.deletable?
      return redirect_to @proposal, alert: "Only draft proposals can be deleted."
    end

    linkable = @proposal.linkable
    if @proposal.destroy
      linkable.log_system_event("Proposal deleted: #{@proposal.title}", user: current_user)
      redirect_to proposals_path, notice: "Proposal was successfully deleted."
    else
      redirect_to @proposal, alert: "Cannot delete proposal with associated tasks."
    end
  end

  def mark_won
    @proposal.assign_attributes(
      status: :won,
      win_loss_reason: params[:proposal][:win_loss_reason]
    )

    if @proposal.save
      redirect_to @proposal, notice: "Proposal marked as Won."
    else
      redirect_to @proposal, alert: @proposal.errors.full_messages.to_sentence
    end
  end

  def mark_lost
    @proposal.assign_attributes(
      status: :lost,
      win_loss_reason: params[:proposal][:win_loss_reason]
    )

    if @proposal.save
      redirect_to @proposal, notice: "Proposal marked as Lost."
    else
      redirect_to @proposal, alert: @proposal.errors.full_messages.to_sentence
    end
  end

  def mark_no_response
    if @proposal.closed?
      redirect_to @proposal, alert: "Proposal is already closed."
    elsif @proposal.update(status: :no_response)
      redirect_to @proposal, notice: "Proposal marked as No response."
    else
      redirect_to @proposal, alert: @proposal.errors.full_messages.to_sentence
    end
  end

  def claim
    if @proposal.unclaimed_inbound?
      @proposal.claim!(current_user)
      redirect_to @proposal, notice: "You are now responsible for this lead."
    else
      redirect_to @proposal, alert: "This proposal is not an unclaimed inbound lead."
    end
  rescue ActiveRecord::RecordInvalid => e
    redirect_to @proposal, alert: e.record.errors.full_messages.to_sentence
  end

  def archive_document
    if @proposal.current_document_url.blank?
      redirect_to @proposal, alert: "No document link to archive."
      return
    end

    @proposal.document_versions.create!(
      label: params[:label].presence || "Archived #{Date.current}",
      url: @proposal.current_document_url,
      archived_by: current_user,
      archived_at: Time.current
    )

    @proposal.update!(current_document_url: params[:new_url])
    redirect_to @proposal, notice: "Document archived and link updated."
  rescue ActiveRecord::RecordInvalid => e
    redirect_to @proposal, alert: e.record.errors.full_messages.to_sentence
  end

  private

  def set_proposal
    @proposal = Proposal.find(params[:id])
  end

  def set_source_proposal
    @source_proposal = Proposal.find_by(id: params[:duplicate_of]) if params[:duplicate_of].present?
  end

  def set_source_conversation
    @conversation = Conversation.find_by(id: params[:conversation_id]) if params[:conversation_id].present?
  end

  def proposal_params
    params.require(:proposal).permit(
      :title, :description, :linkable_type, :linkable_id,
      :status, :estimated_value,
      :date_asked, :date_sent, :expected_close_date, :actual_close_date, :follow_up_from,
      :win_loss_reason, :notes, :current_document_url,
      :responsible_consultant_id,
      collaborating_consultant_ids: []
    )
  end

  def apply_filters(scope)
    scope = scope.where(status: params[:status]) if params[:status].present?
    scope = scope.where(responsible_consultant_id: params[:consultant_id]) if params[:consultant_id].present?
    scope = scope.where(linkable_type: params[:linkable_type]) if params[:linkable_type].present?
    scope = scope.where("title ILIKE ?", "%#{params[:search]}%") if params[:search].present?
    scope
  end
end
