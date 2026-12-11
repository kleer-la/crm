# Proposals: what we offer a prospect or customer, from draft to won/lost.
class ProposalsTool < AuthenticatedTool
  tool_name "proposals"
  operations :list, :get, :create, :update, :mark_won, :mark_lost, :mark_no_response, :claim, :delete
  annotations(read_only_hint: false, destructive_hint: true)

  FIELDS = %i[title description notes estimated_value current_document_url status].freeze
  DATE_FIELDS = %i[date_asked date_sent expected_close_date follow_up_from].freeze
  LONG_FIELDS = %w[description notes].freeze
  EDITABLE_STATUSES = %w[draft sent under_review].freeze

  description <<~MD
    Proposals to a prospect or customer. Lifecycle draft → sent → under_review →
    won | lost | no_response (or cancelled). Proposals sent to a client are
    permanent: close them, never delete them.

    operation=list (default): filters status (default: open ones — draft, sent,
    under_review; "all" for every status), consultant_id (responsible),
    linkable_type + linkable_id (one client), query (title). Newest first.
    operation=get `id`: full proposal with tasks and last 10 activity entries.
    operation=create: linkable_type (Prospect | Customer), linkable_id, title,
    description required; responsible_consultant_id defaults to you.
    A converted prospect cannot take proposals: use its customer.
    operation=update `id` + fields; status only moves among draft, sent,
    under_review (date_sent is set when it becomes sent). Edit description or
    notes in place with `replacements`.
    operation=mark_won / mark_lost `id` + win_loss_reason. Winning for a
    prospect leaves it pending conversion (prospects operation=convert).
    operation=mark_no_response `id`.
    operation=claim `id`: take an unclaimed inbound web lead (owned by Intake);
    its prospect comes along while still owned by Intake.
    operation=delete `id`: drafts only.
    follow_up_from: a future date snoozes the stale alert until then.
    Writes preview unless confirm=true.
  MD

  arguments do
    optional(:operation).filled(:string).description("list | get | create | update | mark_won | mark_lost | mark_no_response | claim | delete")
    optional(:id).filled(:integer).description("The proposal (all but list/create)")
    optional(:query).filled(:string).description("list: part of the title")
    optional(:status).filled(:string).description("list: filter (or 'all'); update: draft | sent | under_review")
    optional(:consultant_id).filled(:integer).description("list: responsible consultant")
    optional(:linkable_type).filled(:string).description("list/create: Prospect | Customer")
    optional(:linkable_id).filled(:integer).description("list/create: the prospect or customer")
    optional(:limit).filled(:integer).description("list: default 25, max 100")
    optional(:title).filled(:string)
    optional(:description).filled(:string)
    optional(:notes).filled(:string)
    optional(:estimated_value).filled(:decimal).description("USD")
    optional(:current_document_url).filled(:string).description("Link to the proposal document")
    optional(:date_asked).filled(:string).description("YYYY-MM-DD")
    optional(:date_sent).filled(:string).description("YYYY-MM-DD")
    optional(:expected_close_date).filled(:string).description("YYYY-MM-DD")
    optional(:follow_up_from).filled(:string).description("YYYY-MM-DD; snoozes the stale alert until then")
    optional(:responsible_consultant_id).filled(:integer)
    optional(:collaborating_consultant_ids).array(:integer).description("Replaces the whole list; [] removes all")
    optional(:win_loss_reason).filled(:string).description("mark_won/mark_lost: why")
    optional(:replacements).array(:hash) do
      required(:field).filled(:string).description("description or notes")
      required(:find).filled(:string).description("Exact text to replace, copied from the current text")
      optional(:replace).value(:string).description("New text; empty string deletes")
      optional(:all).filled(:bool).description("Replace every occurrence")
    end.description("update: in-place edits of description/notes instead of resending them whole")
    optional(:clear).array(:string).description("update: fields to empty (notes, current_document_url, follow_up_from, ...)")
    instance_exec(&AuthenticatedTool::CONFIRM)
  end

  private

  def list(query: nil, status: nil, consultant_id: nil, linkable_type: nil, linkable_id: nil, limit: nil, **)
    scope = Proposal.preload(:linkable).includes(:responsible_consultant)
    if status != "all"
      check_enum!(Proposal, :status, status)
      scope = scope.where(status: status.presence || Proposal::OPEN_STATUSES)
    end
    scope = scope.where(responsible_consultant_id: consultant_id) if consultant_id
    scope = scope.where(linkable: linkable!(linkable_type, linkable_id, allowed: %w[Prospect Customer])) if linkable_type || linkable_id
    scope = scope.where("title ILIKE ?", "%#{Proposal.sanitize_sql_like(query)}%") if query.present?
    listing(:proposals, scope.order(created_at: :desc), limit: limit,
            narrow: "status, consultant_id, linkable_type + linkable_id or query") { |p| proposal_summary(p) }
  end

  def get(id: nil, **)
    proposal = find!(Proposal, id)
    present_proposal(proposal).merge(
      tasks: proposal.tasks.order(:due_date).map { |t| present_task(t).except(:linked_to) },
      recent_activity: proposal.activity_logs.order(occurred_at: :desc).limit(10).map { |a| present_activity(a).except(:on) }
    ).to_json
  end

  def create(linkable_type: nil, linkable_id: nil, confirm: false, responsible_consultant_id: nil,
             collaborating_consultant_ids: nil, **args)
    linkable = linkable!(linkable_type, linkable_id, allowed: %w[Prospect Customer])
    if linkable.is_a?(Prospect) && linkable.converted?
      refuse!("Prospect #{linkable.id} was converted: create the proposal on customer #{linkable.converted_customer_id}")
    end
    refuse!("status: a new proposal starts as draft; send it with update afterwards") if args[:status].present? && args[:status] != "draft"

    proposal = Proposal.new(linkable: linkable, status: :draft)
    write(proposal, confirm: confirm, action: "create") do
      assign(proposal, args)
      proposal.responsible_consultant = consultant!(responsible_consultant_id, "responsible_consultant_id") || current_user
      assign_collaborators(proposal, collaborating_consultant_ids)
      proposal.save!
      nil
    end
  end

  def update(id: nil, confirm: false, responsible_consultant_id: nil, collaborating_consultant_ids: nil,
             replacements: nil, clear: nil, **args)
    proposal = find!(Proposal, id)
    if args[:status].present? && EDITABLE_STATUSES.exclude?(args[:status])
      refuse!("status: update moves among #{EDITABLE_STATUSES.join(', ')}; close with mark_won, mark_lost or mark_no_response")
    end

    write(proposal, confirm: confirm, action: "update") do
      apply_clear(proposal, clear)
      apply_replacements(proposal, replacements, args)
      assign(proposal, args)
      proposal.responsible_consultant = consultant!(responsible_consultant_id, "responsible_consultant_id") if responsible_consultant_id
      assign_collaborators(proposal, collaborating_consultant_ids)
      proposal.save!
      nil
    end
  end

  def mark_won(id: nil, win_loss_reason: nil, confirm: false, **)
    close(id, :won, win_loss_reason, confirm)
  end

  def mark_lost(id: nil, win_loss_reason: nil, confirm: false, **)
    close(id, :lost, win_loss_reason, confirm)
  end

  def mark_no_response(id: nil, confirm: false, **)
    close(id, :no_response, nil, confirm)
  end

  def claim(id: nil, confirm: false, **)
    proposal = find!(Proposal, id)
    refuse!("Proposal #{proposal.id} is not an unclaimed inbound lead") unless proposal.unclaimed_inbound?

    write(proposal, confirm: confirm, action: "claim") do
      proposal.claim!(current_user)
      nil
    end
  end

  def delete(id: nil, confirm: false, **)
    proposal = find!(Proposal, id)
    unless proposal.deletable?
      refuse!("Only drafts can be deleted; proposal #{proposal.id} is #{proposal.status}. " \
              "Close it with mark_won, mark_lost or mark_no_response instead.")
    end

    linkable = proposal.linkable
    write(proposal, confirm: confirm, action: "delete") do
      refuse!(proposal.errors.full_messages.to_sentence.presence || "Could not delete") unless proposal.destroy
      linkable.log_system_event("Proposal deleted: #{proposal.title}", user: current_user)
      nil
    end
  end

  def close(id, status, reason, confirm)
    proposal = find!(Proposal, id)
    refuse!("Proposal #{proposal.id} is already closed (#{proposal.status})") if proposal.closed?

    write(proposal, confirm: confirm, action: "mark_#{status}") do
      proposal.update!(status: status, win_loss_reason: reason)
      nil
    end
  end

  def assign(proposal, args)
    fields = args.slice(*FIELDS)
    check_enum!(Proposal, :status, fields[:status])
    DATE_FIELDS.each { |field| fields[field] = parse_date(args[field], field) if args.key?(field) }
    proposal.assign_attributes(fields)
  end

  CLEARABLE = %w[notes estimated_value current_document_url date_asked date_sent expected_close_date follow_up_from].freeze

  def apply_clear(proposal, fields)
    return if fields.blank?

    unknown = fields - CLEARABLE
    refuse!("clear: cannot empty #{unknown.join(', ')}. Clearable: #{CLEARABLE.join(', ')}") if unknown.any?
    fields.each { |field| proposal.public_send("#{field}=", nil) }
  end

  def apply_replacements(proposal, replacements, args)
    return if replacements.blank?

    patch = LongTextPatch.new(replacements, patchable: LONG_FIELDS, given: args.keys,
                                            current: ->(field) { proposal.public_send(field) }).apply
    refuse!(patch.errors.join("; ")) if patch.errors.any?
    proposal.assign_attributes(patch.fields)
  end
end
