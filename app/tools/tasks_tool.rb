# Tasks: follow-ups hanging from a prospect, customer or proposal.
class TasksTool < AuthenticatedTool
  tool_name "tasks"
  operations :list, :get, :create, :update, :mark_done, :cancel, :reassign, :delete
  annotations(read_only_hint: false, destructive_hint: true)

  FIELDS = %i[title priority status notes].freeze
  LINKABLES = %w[Prospect Customer Proposal].freeze

  description <<~MD
    Tasks linked to a prospect, customer or proposal, assigned to one person.
    Priority low | medium | high; status open | in_progress | done | cancelled.

    operation=list (default): filters status (default: open and in_progress;
    "all" for every status), assigned_to_id, overdue (true), linkable_type +
    linkable_id, query (title). By due date.
    operation=get `id`.
    operation=create: linkable_type, linkable_id, title, due_date (not in the
    past) required; priority defaults to medium; assigned_to_id defaults to the
    record's responsible consultant, else you.
    operation=update `id` + fields.
    operation=mark_done `id`. operation=cancel `id` + cancellation_reason.
    operation=reassign `id` + assigned_to_id. operation=delete `id`.
    Writes preview unless confirm=true.
  MD

  arguments do
    optional(:operation).filled(:string).description("list | get | create | update | mark_done | cancel | reassign | delete")
    optional(:id).filled(:integer).description("The task (all but list/create)")
    optional(:query).filled(:string).description("list: part of the title")
    optional(:status).filled(:string).description("list: filter (or 'all'); update: open | in_progress")
    optional(:overdue).filled(:bool).description("list: only overdue")
    optional(:assigned_to_id).filled(:integer).description("list: filter; create/update/reassign: assignee (ids from users)")
    optional(:linkable_type).filled(:string).description("list/create: Prospect | Customer | Proposal")
    optional(:linkable_id).filled(:integer).description("list/create: the record")
    optional(:limit).filled(:integer).description("list: default 25, max 100")
    optional(:title).filled(:string)
    optional(:due_date).filled(:string).description("YYYY-MM-DD")
    optional(:priority).filled(:string).description("low | medium | high")
    optional(:notes).filled(:string)
    optional(:cancellation_reason).filled(:string).description("cancel: why")
    instance_exec(&AuthenticatedTool::CONFIRM)
  end

  private

  def list(query: nil, status: nil, overdue: nil, assigned_to_id: nil, linkable_type: nil, linkable_id: nil, limit: nil, **)
    scope = Task.preload(:linkable).includes(:assigned_to)
    if status != "all"
      check_enum!(Task, :status, status)
      scope = scope.where(status: status.presence || %w[open in_progress])
    end
    scope = scope.overdue if overdue
    scope = scope.where(assigned_to_id: assigned_to_id) if assigned_to_id
    scope = scope.where(linkable: linkable!(linkable_type, linkable_id, allowed: LINKABLES)) if linkable_type || linkable_id
    scope = scope.where("title ILIKE ?", "%#{Task.sanitize_sql_like(query)}%") if query.present?
    listing(:tasks, scope.order(:due_date, :id), limit: limit,
            narrow: "status, overdue, assigned_to_id, linkable_type + linkable_id or query") { |t| present_task(t).except(:notes) }
  end

  def get(id: nil, **)
    present_task(find!(Task, id)).to_json
  end

  def create(linkable_type: nil, linkable_id: nil, assigned_to_id: nil, due_date: nil, confirm: false, **args)
    linkable = linkable!(linkable_type, linkable_id, allowed: LINKABLES)
    ensure_editable!(linkable)
    task = Task.new(linkable: linkable, status: :open, priority: :medium)
    write(task, confirm: confirm, action: "create") do
      assign(task, args)
      task.due_date = parse_date(due_date, "due_date")
      task.assigned_to = consultant!(assigned_to_id, "assigned_to_id") || default_assignee(linkable) || current_user
      task.save!
      nil
    end
  end

  def update(id: nil, assigned_to_id: nil, due_date: nil, confirm: false, **args)
    task = find!(Task, id)
    if args[:status].present? && %w[open in_progress].exclude?(args[:status])
      refuse!("status: update moves between open and in_progress; use mark_done or cancel")
    end

    write(task, confirm: confirm, action: "update") do
      assign(task, args)
      task.due_date = parse_date(due_date, "due_date") if due_date
      task.assigned_to = consultant!(assigned_to_id, "assigned_to_id") if assigned_to_id
      task.save!
      nil
    end
  end

  def mark_done(id: nil, confirm: false, **)
    task = find!(Task, id)
    write(task, confirm: confirm, action: "mark_done") do
      task.mark_done!
      nil
    end
  end

  def cancel(id: nil, cancellation_reason: nil, confirm: false, **)
    task = find!(Task, id)
    write(task, confirm: confirm, action: "cancel") do
      task.cancel!(cancellation_reason)
      nil
    end
  end

  def reassign(id: nil, assigned_to_id: nil, confirm: false, **)
    task = find!(Task, id)
    refuse!("assigned_to_id is required") if assigned_to_id.blank?
    write(task, confirm: confirm, action: "reassign") do
      task.update!(assigned_to: consultant!(assigned_to_id, "assigned_to_id"))
      nil
    end
  end

  def delete(id: nil, confirm: false, **)
    task = find!(Task, id)
    write(task, confirm: confirm, action: "delete") do
      task.destroy!
      nil
    end
  end

  def assign(task, args)
    fields = args.slice(*FIELDS)
    check_enum!(Task, :priority, fields[:priority])
    check_enum!(Task, :status, fields[:status])
    task.assign_attributes(fields)
  end

  def default_assignee(linkable)
    responsible = linkable.try(:responsible_consultant)
    responsible if responsible&.active? && !responsible.intake?
  end
end
