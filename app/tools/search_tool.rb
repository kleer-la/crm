# One query across the CRM, for "do we have anything on Acme?".
class SearchTool < AuthenticatedTool
  tool_name "search"
  operations :search

  PER_KIND = 10

  description <<~MD
    Searches prospects and customers (company name, typo-tolerant), customer
    contacts and prospects' primary contacts (name or email), and proposals
    (title). Answers up to #{PER_KIND} matches per kind with ids to use with the
    entity tools.
  MD

  arguments do
    optional(:operation).filled(:string).description("'search' (default)")
    required(:query).filled(:string).description("Company, person, email or proposal title")
  end

  private

  def search(query:)
    like = "%#{ApplicationRecord.sanitize_sql_like(query)}%"
    {
      prospects: by_company(Prospect, query, like).map { |p| link(p).merge(status: p.status) },
      customers: by_company(Customer, query, like).map { |c| link(c).merge(status: c.status) },
      contacts: contacts(like),
      proposals: Proposal.where("title ILIKE ?", like).or(Proposal.where(id: Proposal.search_by_title(query).select(:id)))
                         .preload(:linkable).order(updated_at: :desc).limit(PER_KIND)
                         .map { |p| link(p).merge(status: p.status, client: link(p.linkable)) }
    }.to_json
  end

  def by_company(model, query, like)
    model.where("company_name ILIKE ?", like).or(model.where(id: model.search_by_name(query).select(:id)))
         .order(:company_name).limit(PER_KIND)
  end

  def contacts(like)
    customer_contacts = Contact.where("name ILIKE :q OR email ILIKE :q", q: like).includes(:customer).limit(PER_KIND)
                               .map { |c| { name: c.name, email: c.email, contact_id: c.id, of: link(c.customer) } }
    prospect_contacts = Prospect.where("primary_contact_name ILIKE :q OR primary_contact_email ILIKE :q", q: like)
                                .limit(PER_KIND)
                                .map { |p| { name: p.primary_contact_name, email: p.primary_contact_email, of: link(p) } }
    customer_contacts + prospect_contacts
  end
end
