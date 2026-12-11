# The timeline of a record, and logging touchpoints on it.
class ActivityTool < AuthenticatedTool
  tool_name "activity"
  operations :list, :log_touchpoint
  annotations(read_only_hint: false)

  LOGGABLES = %w[Prospect Customer Proposal].freeze

  description <<~MD
    Activity of a prospect, customer or proposal: system events (status
    changes, assignments...) and touchpoints (calls, emails, meetings, chats).
    Append-only: entries are never edited or deleted.

    operation=list (default) `loggable_type`, `loggable_id`; kind=touchpoints
    for touchpoints only. Newest first.
    operation=log_touchpoint `loggable_type`, `loggable_id`, touchpoint_type
    (call | email | meeting | chat | other), content; occurred_at (YYYY-MM-DD
    or ISO time) for something that happened earlier. It is logged as you and
    updates the record's last activity date (and resets a proposal's stale
    alert). Preview unless confirm=true.
  MD

  arguments do
    optional(:operation).filled(:string).description("list | log_touchpoint")
    required(:loggable_type).filled(:string).description("Prospect | Customer | Proposal")
    required(:loggable_id).filled(:integer)
    optional(:kind).filled(:string).description("list: 'all' (default) or 'touchpoints'")
    optional(:limit).filled(:integer).description("list: default 25, max 100")
    optional(:touchpoint_type).filled(:string).description("log_touchpoint: call | email | meeting | chat | other")
    optional(:content).filled(:string).description("log_touchpoint: what happened")
    optional(:occurred_at).filled(:string).description("log_touchpoint: when, default now")
    instance_exec(&AuthenticatedTool::CONFIRM)
  end

  private

  def list(loggable_type:, loggable_id:, kind: nil, limit: nil, **)
    loggable = linkable!(loggable_type, loggable_id, allowed: LOGGABLES)
    scope = loggable.activity_logs.includes(:user).order(occurred_at: :desc, id: :desc)
    scope = scope.touchpoint if kind == "touchpoints"
    listing(:activity, scope, limit: limit, narrow: "kind=touchpoints") { |entry| present_activity(entry).except(:on) }
  end

  def log_touchpoint(loggable_type:, loggable_id:, touchpoint_type: nil, content: nil, occurred_at: nil, confirm: false, **)
    loggable = linkable!(loggable_type, loggable_id, allowed: LOGGABLES)
    ensure_editable!(loggable)
    check_enum!(ActivityLog, :touchpoint_type, touchpoint_type)
    entry = loggable.activity_logs.build(entry_type: :touchpoint, touchpoint_type: touchpoint_type, content: content,
                                         user: current_user, occurred_at: parse_time(occurred_at))
    write(entry, confirm: confirm, action: "log_touchpoint") do
      entry.save!
      nil
    end
  end

  def parse_time(value)
    return Time.current if value.blank?
    return Date.iso8601(value).in_time_zone if value.match?(/\A\d{4}-\d{2}-\d{2}\z/)

    Time.zone.iso8601(value)
  rescue ArgumentError, Date::Error
    refuse!("occurred_at: #{value.inspect} is not a date or ISO time")
  end
end
