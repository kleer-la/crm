# Prospects: companies being pursued, with their contact inline.
class ProspectsTool < AuthenticatedTool
  tool_name "prospects"
  operations :list, :get, :create, :update, :disqualify, :convert
  annotations(read_only_hint: false)

  FIELDS = %i[company_name primary_contact_name primary_contact_email primary_contact_phone industry country
              source status estimated_value].freeze
  ACTIVE = %w[new_prospect contacted qualified].freeze

  description <<~MD
    Prospects (leads): companies being pursued, with one primary contact inline.
    Lifecycle new_prospect → contacted → qualified → converted, or disqualified
    (reversible by updating the status).

    operation=list (default): filters status (default: the active ones —
    new_prospect, contacted, qualified; "all" for every status), source,
    consultant_id (responsible), query (company name). Most recent activity first.
    operation=get `id`: the prospect with its proposals, tasks and last 10 activity entries.
    operation=create: company_name, primary_contact_name and primary_contact_email
    required; responsible_consultant_id defaults to you.
    operation=update `id` + fields to change. A converted prospect is read-only.
    operation=disqualify `id` + disqualification_reason.
    operation=convert `id`: turns it into a customer (irreversible). The customer
    gets the company data, the primary contact and the collaborating consultants;
    proposals and tasks move to it. Writes preview unless confirm=true.
  MD

  arguments do
    optional(:operation).filled(:string).description("list | get | create | update | disqualify | convert")
    optional(:id).filled(:integer).description("get/update/disqualify/convert: the prospect")
    optional(:query).filled(:string).description("list: part of the company name")
    optional(:status).filled(:string).description("list: filter (or 'all'); create/update: new_prospect | contacted | qualified | disqualified")
    optional(:source).filled(:string).description("list: filter; create/update: referral | inbound | outbound | event | other")
    optional(:consultant_id).filled(:integer).description("list: responsible consultant")
    optional(:limit).filled(:integer).description("list: default 25, max 100")
    optional(:company_name).filled(:string)
    optional(:primary_contact_name).filled(:string)
    optional(:primary_contact_email).filled(:string)
    optional(:primary_contact_phone).filled(:string)
    optional(:industry).filled(:string)
    optional(:country).filled(:string)
    optional(:estimated_value).filled(:decimal).description("Rough opportunity value, USD")
    optional(:responsible_consultant_id).filled(:integer)
    optional(:collaborating_consultant_ids).array(:integer).description("Replaces the whole list; [] removes all")
    optional(:disqualification_reason).filled(:string).description("disqualify: why")
    instance_exec(&AuthenticatedTool::CONFIRM)
  end

  private

  def list(query: nil, status: nil, source: nil, consultant_id: nil, limit: nil, **)
    scope = Prospect.includes(:responsible_consultant, :collaborating_consultants, :converted_customer)
    if status != "all"
      check_enum!(Prospect, :status, status)
      scope = scope.where(status: status.presence || ACTIVE)
    end
    check_enum!(Prospect, :source, source)
    scope = scope.where(source: source) if source.present?
    scope = scope.where(responsible_consultant_id: consultant_id) if consultant_id
    scope = scope.where("company_name ILIKE ?", "%#{Prospect.sanitize_sql_like(query)}%") if query.present?
    scope = scope.order(last_activity_date: :desc, id: :desc)
    listing(:prospects, scope, limit: limit, narrow: "status, source, consultant_id or query") do |prospect|
      present_prospect(prospect).except(:collaborating_consultants, :disqualification_reason)
    end
  end

  def get(id: nil, **)
    prospect = find!(Prospect, id)
    present_prospect(prospect).merge(
      proposals: prospect.proposals.order(created_at: :desc).map { |p| proposal_summary(p).except(:client) },
      tasks: prospect.tasks.where(status: %i[open in_progress]).order(:due_date).map { |t| present_task(t).except(:linked_to) },
      recent_activity: prospect.activity_logs.order(occurred_at: :desc).limit(10).map { |a| present_activity(a).except(:on) }
    ).to_json
  end

  def create(confirm: false, responsible_consultant_id: nil, collaborating_consultant_ids: nil, **args)
    prospect = Prospect.new(date_added: Date.current, last_activity_date: Date.current, status: :new_prospect)
    write(prospect, confirm: confirm, action: "create") do
      assign(prospect, args)
      prospect.responsible_consultant = consultant!(responsible_consultant_id, "responsible_consultant_id") || current_user
      assign_collaborators(prospect, collaborating_consultant_ids)
      prospect.save!
      nil
    end
  end

  def update(id: nil, confirm: false, responsible_consultant_id: nil, collaborating_consultant_ids: nil, **args)
    prospect = find!(Prospect, id)
    ensure_editable!(prospect)
    write(prospect, confirm: confirm, action: "update") do
      assign(prospect, args)
      prospect.responsible_consultant = consultant!(responsible_consultant_id, "responsible_consultant_id") if responsible_consultant_id
      assign_collaborators(prospect, collaborating_consultant_ids)
      prospect.save!
      nil
    end
  end

  def disqualify(id: nil, disqualification_reason: nil, confirm: false, **)
    prospect = find!(Prospect, id)
    ensure_editable!(prospect)
    refuse!("disqualification_reason is required") if disqualification_reason.blank?
    write(prospect, confirm: confirm, action: "disqualify") do
      prospect.update!(status: :disqualified, disqualification_reason: disqualification_reason)
      nil
    end
  end

  def convert(id: nil, confirm: false, **)
    prospect = find!(Prospect, id)
    write(prospect, confirm: confirm, action: "convert") do
      customer = ConvertProspectService.new(prospect, current_user).call
      { customer: present_customer(customer), moved: { proposals: customer.proposals.count, tasks: customer.tasks.count } }
    rescue ConvertProspectService::ConversionError => e
      refuse!(e.message)
    end
  end

  def assign(prospect, args)
    fields = args.slice(*FIELDS)
    check_enum!(Prospect, :status, fields[:status])
    refuse!("Use operation=convert to convert a prospect") if fields[:status] == "converted"
    check_enum!(Prospect, :source, fields[:source])
    prospect.assign_attributes(fields)
  end
end
