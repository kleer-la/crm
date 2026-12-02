class ConversationsController < ApplicationController
  before_action :set_conversation, only: [ :show, :older_messages, :assign, :link, :linkable_search, :close, :reopen ]

  def index
    @conversations = Conversation.recent
    # Default to open conversations unless explicitly set
    status_filter = params[:status] || "open"
    @conversations = @conversations.where(status: status_filter) unless status_filter == "all"
    @conversations = @conversations.where(platform: params[:platform]) if params[:platform].present?
    @conversations = @conversations.search_by_contact(params[:q]) if params[:q].present?
  end

  def show
    @messages = @conversation.messages.includes(:user).order(sent_at: :desc).limit(50).reverse
    @has_older = @conversation.messages.count > 50
    @conversation.mark_as_read!(current_user)
  end

  def older_messages
    before = Time.zone.parse(params[:before])
    @messages = @conversation.messages.includes(:user).where("sent_at < ?", before).order(sent_at: :desc).limit(50).reverse
    @has_older = @messages.any? && @conversation.messages.where("sent_at < ?", @messages.first.sent_at).exists?

    render partial: "conversations/older_messages", locals: {
      messages: @messages, conversation: @conversation, has_older: @has_older
    }
  end

  def assign
    @conversation.update!(assigned_user_id: params[:assigned_user_id])
    redirect_to @conversation, notice: "Conversation assigned."
  end

  def link
    if @conversation.update(linkable_type: params[:linkable_type].presence, linkable_id: params[:linkable_id].presence)
      redirect_to @conversation, notice: @conversation.linkable ? "Conversation linked." : "Conversation unlinked."
    else
      redirect_to @conversation, alert: @conversation.errors.full_messages.to_sentence
    end
  end

  # Results for the "Link to" search box: customers and unconverted prospects whose
  # name contains the query.
  def linkable_search
    @query = params[:q].to_s.strip
    @results = []

    if @query.length >= 2
      like = "%#{ActiveRecord::Base.sanitize_sql_like(@query)}%"
      @results = Customer.where("company_name ILIKE ?", like).order(:company_name).limit(10).to_a +
                 Prospect.where.not(status: :converted).where("company_name ILIKE ?", like).order(:company_name).limit(10).to_a
    end

    render partial: "conversations/linkable_results",
           locals: { conversation: @conversation, query: @query, results: @results }
  end

  def close
    @conversation.closed!
    redirect_to @conversation, notice: "Conversation closed."
  end

  def reopen
    @conversation.open!
    redirect_to @conversation, notice: "Conversation reopened."
  end

  private

  def set_conversation
    @conversation = Conversation.find(params[:id])
  end
end
