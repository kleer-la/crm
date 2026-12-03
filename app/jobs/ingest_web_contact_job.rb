class IngestWebContactJob < ApplicationJob
  queue_as :default

  INTAKE_EMAIL = User::INTAKE_EMAIL

  def perform(contact_payload)
    intake_user = User.find_by!(email: INTAKE_EMAIL)

    ActiveRecord::Base.transaction do
      linkable = resolve_linkable(contact_payload) || create_prospect!(contact_payload, intake_user)
      create_draft_proposal!(linkable, contact_payload, intake_user)
      log_inbound_touchpoint!(linkable, contact_payload)
    end
  end

  private

  def resolve_linkable(payload)
    company = payload["company"]
    return resolve_by_email(payload["email"]) if company.blank?

    # Duplicates CsvImportExecutionService#find_linkable logic.
    # Extract to a shared LinkableMatcher when a third caller appears.
    linkable = Customer.where("company_name ILIKE ?", company).first
    linkable ||= Prospect.where("company_name ILIKE ?", company).first

    unless linkable
      linkable = Customer.search_by_name(company).first
      linkable ||= Prospect.search_by_name(company).first
    end

    # A repeat sender whose company didn't match: their email is already taken by an
    # existing prospect or customer contact, so attach to that instead of failing.
    linkable || resolve_by_email(payload["email"])
  end

  # The form doesn't require a company, and a repeat sender may spell it differently:
  # the sender's email is the fallback key.
  def resolve_by_email(email)
    return nil if email.blank?

    Prospect.where("primary_contact_email ILIKE ?", email).first ||
      Contact.where("email ILIKE ?", email).first&.customer
  end

  # Placeholder company for submissions without one; unique enough not to collide with a
  # real company, and obvious enough for a consultant to rename.
  def company_name_for(payload)
    payload["company"].presence || "#{payload["name"]} (#{payload["email"]})"
  end

  def create_prospect!(payload, intake_user)
    Prospect.create!(
      company_name: company_name_for(payload),
      primary_contact_name: payload["name"],
      primary_contact_email: payload["email"],
      source: :inbound,
      status: :new_prospect,
      responsible_consultant: intake_user,
      date_added: Date.current,
      last_activity_date: Date.current
    )
  end

  def create_draft_proposal!(linkable, payload, intake_user)
    Proposal.create!(
      title: "Inbound web lead — #{payload["company"].presence || linkable.company_name}",
      description: "Lead captured from the marketing site. See activity log for the original message.",
      status: :draft,
      notes: payload["context"],
      linkable: linkable,
      responsible_consultant: intake_user
    )
  end

  def log_inbound_touchpoint!(linkable, payload)
    message = payload["message"].presence || "No message provided"
    linkable.log_touchpoint(
      touchpoint_type: :other,
      content: "Inbound web message: #{message}",
      user: nil
    )
  end
end
