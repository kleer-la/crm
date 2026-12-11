# The dashboard in one call: what needs attention across the pipeline.
class PipelineTool < AuthenticatedTool
  tool_name "pipeline"
  operations :summary

  LIST_LIMIT = 15

  description <<~MD
    Pipeline overview: open pipeline value and count by status, active prospects
    by status, and what needs attention — stale proposals (no touchpoint in
    #{Proposal::STALE_DAYS} days), won proposals whose prospect is not converted
    yet, unclaimed inbound web leads, and overdue tasks. Optional
    `consultant_id` narrows everything to one responsible consultant (task
    assignee for tasks). Attention lists show up to #{LIST_LIMIT} items each,
    with their totals.
  MD

  arguments do
    optional(:operation).filled(:string).description("'summary' (default)")
    optional(:consultant_id).filled(:integer).description("Only this consultant's records (ids from users)")
  end

  private

  def summary(consultant_id: nil)
    proposals = Proposal.open
    prospects = Prospect.where(status: %i[new_prospect contacted qualified])
    tasks = Task.overdue
    if consultant_id
      proposals = proposals.where(responsible_consultant_id: consultant_id)
      prospects = prospects.where(responsible_consultant_id: consultant_id)
      tasks = tasks.where(assigned_to_id: consultant_id)
    end
    {
      open_pipeline_value: money(proposals.sum(:estimated_value)),
      open_proposals_by_status: proposals.group(:status).count,
      active_prospects_by_status: prospects.group(:status).count,
      stale_proposals: few(proposals.stale.preload(:linkable, :responsible_consultant).order(:last_activity_date)) { |p| proposal_summary(p) },
      pending_conversion: few(proposals_scope(consultant_id).pending_conversion.preload(:linkable)) { |p| proposal_summary(p) },
      unclaimed_inbound_leads: few(Proposal.unclaimed_inbound.preload(:linkable).order(created_at: :desc)) { |p| proposal_summary(p) },
      overdue_tasks: few(tasks.preload(:linkable, :assigned_to).order(:due_date)) { |t| present_task(t).except(:notes) }
    }.to_json
  end

  def proposals_scope(consultant_id)
    consultant_id ? Proposal.where(responsible_consultant_id: consultant_id) : Proposal.all
  end

  def few(scope, &block)
    { total: scope.count, items: scope.limit(LIST_LIMIT).map(&block) }
  end
end
