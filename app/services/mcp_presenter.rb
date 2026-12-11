# How CRM records read in MCP answers: ids, enums as strings, money as strings
# with two decimals (USD), ISO dates, people as {id, name}, polymorphic links
# as {type, id, name}, and the web URL so the user can open the record.
module McpPresenter
  include Rails.application.routes.url_helpers

  def present(record)
    case record
    when Prospect then present_prospect(record)
    when Customer then present_customer(record)
    when Contact then present_contact(record)
    when Proposal then present_proposal(record)
    when Task then present_task(record)
    when ActivityLog then present_activity(record)
    when MetaAlert then present_meta_alert(record)
    else raise ArgumentError, "No MCP presentation for #{record.class}"
    end
  end

  def present_prospect(prospect)
    {
      id: prospect.id, company_name: prospect.company_name, status: prospect.status,
      source: prospect.source, industry: prospect.industry, country: prospect.country,
      primary_contact_name: prospect.primary_contact_name, primary_contact_email: prospect.primary_contact_email,
      primary_contact_phone: prospect.primary_contact_phone, estimated_value: money(prospect.estimated_value),
      responsible_consultant: person(prospect.responsible_consultant),
      collaborating_consultants: prospect.collaborating_consultants.map { |user| person(user) },
      disqualification_reason: prospect.disqualification_reason,
      converted_customer: prospect.converted_customer && link(prospect.converted_customer),
      date_added: prospect.date_added&.iso8601, last_activity_date: prospect.last_activity_date&.iso8601,
      read_only: prospect.read_only?, url: prospect_url(prospect)
    }.compact
  end

  def present_customer(customer)
    {
      id: customer.id, company_name: customer.company_name, status: customer.status, strategy: customer.strategy,
      industry: customer.industry, country: customer.country, total_revenue: money(customer.total_revenue),
      responsible_consultant: person(customer.responsible_consultant),
      collaborating_consultants: customer.collaborating_consultants.map { |user| person(user) },
      date_became_customer: customer.date_became_customer&.iso8601,
      last_activity_date: customer.last_activity_date&.iso8601, url: customer_url(customer)
    }.compact
  end

  def present_contact(contact)
    { id: contact.id, customer: link(contact.customer), name: contact.name, email: contact.email,
      phone: contact.phone, role_title: contact.role_title, primary: contact.primary }.compact
  end

  def present_proposal(proposal)
    {
      id: proposal.id, title: proposal.title, status: proposal.status, client: link(proposal.linkable),
      estimated_value: money(proposal.estimated_value), description: proposal.description, notes: proposal.notes,
      responsible_consultant: person(proposal.responsible_consultant),
      collaborating_consultants: proposal.collaborating_consultants.map { |user| person(user) },
      date_asked: proposal.date_asked&.iso8601, date_sent: proposal.date_sent&.iso8601,
      expected_close_date: proposal.expected_close_date&.iso8601,
      actual_close_date: proposal.actual_close_date&.iso8601, follow_up_from: proposal.follow_up_from&.iso8601,
      win_loss_reason: proposal.win_loss_reason, current_document_url: proposal.current_document_url,
      last_activity_date: proposal.last_activity_date&.iso8601,
      unclaimed_inbound: proposal.unclaimed_inbound? || nil, pending_conversion: proposal.pending_conversion? || nil,
      url: proposal_url(proposal)
    }.compact
  end

  # Lists show proposals without their long texts.
  def proposal_summary(proposal)
    present_proposal(proposal).except(:description, :notes, :collaborating_consultants, :win_loss_reason,
                                      :current_document_url)
  end

  def present_task(task)
    {
      id: task.id, title: task.title, status: task.status, priority: task.priority,
      due_date: task.due_date&.iso8601, overdue: overdue?(task) || nil, linked_to: link(task.linkable),
      assigned_to: person(task.assigned_to), notes: task.notes, cancellation_reason: task.cancellation_reason,
      completed_at: task.completed_at&.iso8601, url: task_url(task)
    }.compact
  end

  def present_activity(entry)
    { id: entry.id, on: link(entry.loggable), kind: entry.touchpoint? ? entry.touchpoint_type : "system",
      content: entry.content, by: entry.user && person(entry.user),
      occurred_at: entry.occurred_at&.iso8601 }.compact
  end

  def present_conversation(conversation)
    { id: conversation.id, platform: conversation.platform, contact: conversation.display_name,
      status: conversation.status, last_message_at: conversation.last_message_at&.iso8601,
      assigned_to: person(conversation.assigned_user), linked_to: link(conversation.linkable),
      url: conversation_url(conversation) }.compact
  end

  # Inbound messages are from the contact; outbound ones name who sent them
  # when known. Media carries only its type (and caption, if any).
  def present_message(message)
    { id: message.id, direction: message.direction, from: message.inbound? ? "contact" : message.author_label,
      type: message.message_type, content: message.content, sent_at: message.sent_at.iso8601,
      delivery_status: message.delivery_status, not_delivered_reason: message.delivery_error_reason }.compact
  end

  def present_meta_alert(alert)
    { id: alert.id, platform: alert.platform, field: alert.field, severity: alert.severity,
      summary: alert.summary, payload: alert.payload, received_at: alert.received_at.iso8601,
      acknowledged_at: alert.acknowledged_at&.iso8601, acknowledged_by: person(alert.acknowledged_by),
      url: admin_meta_alerts_url(field: alert.field) }.compact
  end

  def person(user) = user && { id: user.id, name: user.name }

  def link(record)
    return unless record

    name = record.try(:company_name) || record.try(:title) || record.try(:name)
    { type: record.class.name, id: record.id, name: name }
  end

  def money(value) = value && format("%.2f", value)

  private

  def overdue?(task) = task.due_date && task.due_date < Date.current && (task.open? || task.in_progress?)

  def default_url_options = Rails.application.routes.default_url_options
end
