# Customers: client companies, with many contacts.
class CustomersTool < AuthenticatedTool
  tool_name "customers"
  operations :list, :get, :create, :update
  annotations(read_only_hint: false)

  FIELDS = %i[company_name industry country status strategy date_became_customer].freeze

  description <<~MD
    Customers: client companies. Status active | inactive | at_risk; strategy
    keep | attract | recapture | expand. total_revenue is computed from won
    proposals and cannot be set.

    operation=list (default): filters status, strategy, consultant_id
    (responsible), query (company name). Alphabetical.
    operation=get `id`: the customer with contacts, proposals, open tasks and
    last 10 activity entries.
    operation=create: company_name and a first contact (contact_name,
    contact_email) required — a customer always has at least one contact.
    responsible_consultant_id defaults to you. Customers usually come from
    converting a prospect (prospects operation=convert), not from create.
    operation=update `id` + fields to change. Contacts are edited with the
    contacts tool. Writes preview unless confirm=true.
  MD

  arguments do
    optional(:operation).filled(:string).description("list | get | create | update")
    optional(:id).filled(:integer).description("get/update: the customer")
    optional(:query).filled(:string).description("list: part of the company name")
    optional(:status).filled(:string).description("active | inactive | at_risk")
    optional(:strategy).filled(:string).description("keep | attract | recapture | expand")
    optional(:consultant_id).filled(:integer).description("list: responsible consultant")
    optional(:limit).filled(:integer).description("list: default 25, max 100")
    optional(:company_name).filled(:string)
    optional(:industry).filled(:string)
    optional(:country).filled(:string)
    optional(:date_became_customer).filled(:string).description("YYYY-MM-DD; create defaults to today")
    optional(:responsible_consultant_id).filled(:integer)
    optional(:collaborating_consultant_ids).array(:integer).description("Replaces the whole list; [] removes all")
    optional(:contact_name).filled(:string).description("create: first contact's name")
    optional(:contact_email).filled(:string).description("create: first contact's email")
    optional(:contact_phone).filled(:string).description("create: first contact's phone")
    optional(:contact_role_title).filled(:string).description("create: first contact's role")
    instance_exec(&AuthenticatedTool::CONFIRM)
  end

  private

  def list(query: nil, status: nil, strategy: nil, consultant_id: nil, limit: nil, **)
    check_enum!(Customer, :status, status)
    check_enum!(Customer, :strategy, strategy)
    scope = Customer.includes(:responsible_consultant)
    scope = scope.where(status: status) if status.present?
    scope = scope.where(strategy: strategy) if strategy.present?
    scope = scope.where(responsible_consultant_id: consultant_id) if consultant_id
    scope = scope.where("company_name ILIKE ?", "%#{Customer.sanitize_sql_like(query)}%") if query.present?
    listing(:customers, scope.order(:company_name), limit: limit, narrow: "status, strategy, consultant_id or query") do |customer|
      present_customer(customer).except(:collaborating_consultants)
    end
  end

  def get(id: nil, **)
    customer = find!(Customer, id)
    present_customer(customer).merge(
      contacts: customer.contacts.order(primary: :desc, name: :asc).map { |c| present_contact(c).except(:customer) },
      proposals: customer.proposals.order(created_at: :desc).map { |p| proposal_summary(p).except(:client) },
      tasks: customer.tasks.where(status: %i[open in_progress]).order(:due_date).map { |t| present_task(t).except(:linked_to) },
      recent_activity: customer.activity_logs.order(occurred_at: :desc).limit(10).map { |a| present_activity(a).except(:on) }
    ).to_json
  end

  def create(confirm: false, responsible_consultant_id: nil, collaborating_consultant_ids: nil,
             contact_name: nil, contact_email: nil, contact_phone: nil, contact_role_title: nil, **args)
    refuse!("contact_name and contact_email are required: a customer has at least one contact") if contact_name.blank? || contact_email.blank?

    customer = Customer.new(status: :active, last_activity_date: Date.current, date_became_customer: Date.current,
                            total_revenue: 0)
    write(customer, confirm: confirm, action: "create") do
      assign(customer, args)
      customer.responsible_consultant = consultant!(responsible_consultant_id, "responsible_consultant_id") || current_user
      assign_collaborators(customer, collaborating_consultant_ids)
      customer.contacts.build(name: contact_name, email: contact_email, phone: contact_phone,
                              role_title: contact_role_title, primary: true)
      customer.save!
      { contact: present_contact(customer.contacts.first).except(:customer) }
    end
  end

  def update(id: nil, confirm: false, responsible_consultant_id: nil, collaborating_consultant_ids: nil, **args)
    customer = find!(Customer, id)
    write(customer, confirm: confirm, action: "update") do
      assign(customer, args)
      customer.responsible_consultant = consultant!(responsible_consultant_id, "responsible_consultant_id") if responsible_consultant_id
      assign_collaborators(customer, collaborating_consultant_ids)
      customer.save!
      nil
    end
  end

  def assign(customer, args)
    fields = args.slice(*FIELDS)
    check_enum!(Customer, :status, fields[:status])
    check_enum!(Customer, :strategy, fields[:strategy])
    fields[:date_became_customer] = parse_date(fields[:date_became_customer], "date_became_customer") if fields.key?(:date_became_customer)
    customer.assign_attributes(fields)
  end
end
