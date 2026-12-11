# Base for the CRM tools: the server answers "Unauthorized" before running
# `call` when the token resolves to nobody. Permissions are the web UI's: any
# active consultant or admin may do everything on business records (flat team);
# a few tools add `requires_admin`.
#
# Writes go through `write`, the confirm two-step shared with Keventer and
# Fugazzeta: the operation really runs, inside a savepoint, and is rolled back
# unless confirm is true. The preview is therefore exactly what saving would
# do (callbacks, services, validations), and leaves nothing behind: activity
# logs and revenue recalculation run after commit, which a rolled-back
# savepoint never reaches.
class AuthenticatedTool < ApplicationTool
  include McpPresenter

  authorize { current_user.present? }

  # fast-mcp ANDs every authorize block up the hierarchy.
  def self.requires_admin
    authorize { current_user&.admin? }
  end

  CONFIRM = -> { optional(:confirm).filled(:bool).description("Writes: false (default) previews, true saves") }

  private

  # record: what the operation changes (presented before and after).
  # The block runs the operation; it may return a hash of extra fields for
  # the answer (e.g. the customer a conversion created).
  def write(record, confirm:, action:)
    before = record.persisted? ? present(record) : nil
    result = nil
    ApplicationRecord.transaction(requires_new: true) do
      extra = yield || {}
      result = outcome(record, before, action, extra, confirm)
      raise ActiveRecord::Rollback unless confirm
    end
    result.to_json
  end

  def outcome(record, before, action, extra, confirm)
    body = { status: confirm ? "saved" : "preview", action: action }
    if record.destroyed?
      body[:deleted] = before
    else
      # A fresh copy, not record.reload: reload forgets previous_changes, which
      # the after_commit callbacks (activity log, revenue) still need to read.
      after = present(record.class.find(record.id))
      body[:changes] = diff(before, after) if before
      body[record.model_name.element.to_sym] = after
    end
    body.merge!(extra)
    body[:note] = "Nothing was saved. Call again with confirm=true to apply this." unless confirm
    body
  end

  def diff(before, after)
    (before.keys | after.keys).each_with_object({}) do |key, changes|
      next if key == :updated_at || before[key] == after[key]

      changes[key] = [ before[key], after[key] ]
    end
  end

  # Records that cannot change any more, refused before any write.
  def ensure_editable!(prospect)
    return unless prospect.is_a?(Prospect) && prospect.read_only?

    refuse!("Prospect #{prospect.id} was converted to customer #{prospect.converted_customer_id} and is read-only. " \
            "Work on the customer instead.")
  end

  # Replaces the collaborating consultants of a prospect, customer or proposal.
  def assign_collaborators(record, ids)
    return if ids.nil?

    users = ids.map { |id| consultant!(id, "collaborating_consultant_ids") }
    record.collaborating_consultants = users
  end

  # The record a proposal, task or touchpoint hangs from.
  def linkable!(type, id, allowed:)
    unless allowed.include?(type)
      refuse!("linkable_type must be one of #{allowed.join(', ')}#{" (got #{type.inspect})" if type.present?}")
    end
    find!(type.constantize, id, noun: type.downcase)
  end
end
