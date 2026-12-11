# Read-only access to the inbox conversations. Only the platforms in
# PLATFORMS are exposed; the rest answer as if they did not exist. Sending
# messages is out of scope (Meta's 24-hour window and templates).
class ConversationsTool < AuthenticatedTool
  tool_name "conversations"
  operations :list, :get

  PLATFORMS = %w[instagram].freeze
  STATUSES = %w[open closed all].freeze
  DEFAULT_MESSAGES = 50

  description <<~MD
    Inbox conversations (Instagram), read-only: nothing can be sent from here.

    operation=list (default): most recent activity first. status open
    (default) | closed | all; q matches the contact name; filter by the linked
    record (`linkable_type` Prospect | Customer, `linkable_id`) or by
    `assigned_to_id`.
    operation=get `id`: the conversation and its last messages, oldest first
    (default 50, max 100). For earlier ones pass `before` = the sent_at of the
    first message returned. Reading here does not mark it as read in the CRM.
  MD

  arguments do
    optional(:operation).filled(:string).description("list | get")
    optional(:id).filled(:integer).description("get: conversation id")
    optional(:status).filled(:string).description("list: open (default) | closed | all")
    optional(:q).filled(:string).description("list: contact name")
    optional(:linkable_type).filled(:string).description("list: Prospect | Customer")
    optional(:linkable_id).filled(:integer)
    optional(:assigned_to_id).filled(:integer).description("list: user id")
    optional(:before).filled(:string).description("get: ISO time; messages sent before it")
    optional(:limit).filled(:integer).description("list: default 25; get: messages, default 50; max 100")
  end

  private

  def list(status: nil, q: nil, linkable_type: nil, linkable_id: nil, assigned_to_id: nil, limit: nil, **)
    status ||= "open"
    refuse!("status: unknown value #{status.inspect}. Valid ones: #{STATUSES.join(', ')}") unless STATUSES.include?(status)

    scope = Conversation.where(platform: PLATFORMS).includes(:assigned_user, :linkable)
    scope = scope.where(status: status) unless status == "all"
    scope = scope.where(assigned_user_id: assigned_to_id) if assigned_to_id
    if linkable_type || linkable_id
      linkable = linkable!(linkable_type, linkable_id, allowed: %w[Prospect Customer])
      scope = scope.where(linkable: linkable)
    end
    if q.present?
      like = "%#{ActiveRecord::Base.sanitize_sql_like(q)}%"
      scope = scope.where("contact_name ILIKE ?", like)
    end
    scope = scope.order(Arel.sql("last_message_at DESC NULLS LAST"), id: :desc)
    listing(:conversations, scope, limit: limit, narrow: "q, status or linkable") { |c| present_conversation(c) }
  end

  def get(id: nil, before: nil, limit: nil, **)
    conversation = find!(Conversation.where(platform: PLATFORMS), id, noun: "conversation")
    scope = conversation.messages.includes(:user, :conversation).order(sent_at: :desc, id: :desc)
    scope = scope.where("sent_at < ?", parse_before(before)) if before
    count = (limit || DEFAULT_MESSAGES).to_i.clamp(1, MAX_LIMIT)
    messages = scope.limit(count + 1).to_a
    older = messages.size > count
    messages = messages.first(count).reverse

    present_conversation(conversation).merge(
      messages: messages.map { |m| present_message(m) },
      older_messages: older,
      note: (older ? "There are earlier messages: pass before=#{messages.first.sent_at.iso8601}." : nil)
    ).compact.to_json
  end

  def parse_before(value)
    Time.zone.iso8601(value)
  rescue ArgumentError
    refuse!("before: #{value.inspect} is not an ISO time")
  end
end
