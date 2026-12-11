# The people at a customer. (A prospect's contact lives on the prospect itself.)
class ContactsTool < AuthenticatedTool
  tool_name "contacts"
  operations :list, :create, :update, :delete
  annotations(read_only_hint: false, destructive_hint: true)

  FIELDS = %i[name email phone role_title primary].freeze

  description <<~MD
    Contacts of a customer (a prospect's single contact is edited on the
    prospect). One contact per customer is primary: marking another one primary
    moves the flag.

    operation=list (default) `customer_id`.
    operation=create `customer_id`, name, email (+ phone, role_title, primary).
    operation=update `id` + fields to change.
    operation=delete `id`: the last contact of a customer cannot be removed;
    removing the primary one makes the oldest remaining contact primary.
    Writes preview unless confirm=true.
  MD

  arguments do
    optional(:operation).filled(:string).description("list | create | update | delete")
    optional(:id).filled(:integer).description("update/delete: the contact")
    optional(:customer_id).filled(:integer).description("list/create: the customer")
    optional(:name).filled(:string)
    optional(:email).filled(:string)
    optional(:phone).filled(:string)
    optional(:role_title).filled(:string)
    optional(:primary).filled(:bool)
    instance_exec(&AuthenticatedTool::CONFIRM)
  end

  private

  def list(customer_id: nil, **)
    customer = find!(Customer, customer_id)
    { customer: link(customer),
      contacts: customer.contacts.order(primary: :desc, name: :asc).map { |c| present_contact(c).except(:customer) } }.to_json
  end

  def create(customer_id: nil, confirm: false, **args)
    contact = find!(Customer, customer_id).contacts.build
    write(contact, confirm: confirm, action: "create") do
      contact.update!(args.slice(*FIELDS))
      nil
    end
  end

  def update(id: nil, confirm: false, **args)
    contact = find!(Contact, id)
    write(contact, confirm: confirm, action: "update") do
      contact.update!(args.slice(*FIELDS))
      nil
    end
  end

  def delete(id: nil, confirm: false, **)
    contact = find!(Contact, id)
    write(contact, confirm: confirm, action: "delete") do
      contact.remove!
      nil
    rescue Contact::LastContactError => e
      refuse!(e.message)
    end
  end
end
