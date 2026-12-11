# The consultants a record can be assigned to: how names become the ids the
# write operations take.
class UsersTool < AuthenticatedTool
  tool_name "users"
  operations :list

  description <<~MD
    Active consultants and admins who can be responsible, collaborating or
    assigned to a task. Use it to turn a name into the id the other tools take.
    operation=list (default), optional `query` (part of the name or email).
  MD

  arguments do
    optional(:operation).filled(:string).description("'list' (default)")
    optional(:query).filled(:string).description("Part of the name or email")
  end

  private

  def list(query: nil)
    users = User.assignable.order(:name)
    users = users.where("name ILIKE :q OR email ILIKE :q", q: "%#{User.sanitize_sql_like(query)}%") if query.present?
    { me: person(current_user),
      users: users.map { |user| { id: user.id, name: user.name, email: user.email, role: user.role } } }.to_json
  end
end
