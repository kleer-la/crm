# Admins review the WhatsApp Business Account notifications Meta sent.
class MetaAlertsTool < AuthenticatedTool
  tool_name "meta_alerts"
  requires_admin
  operations :list, :acknowledge
  annotations(read_only_hint: false)

  description <<~MD
    Admins only. WhatsApp Business Account notifications from Meta (number
    quality, template reviews, account restrictions...), newest first.
    operation=list (default): not yet acknowledged ones; all=true includes
    acknowledged; `field` filters (e.g. message_template_status_update).
    operation=acknowledge `id`: marks it handled. Preview unless confirm=true.
  MD

  arguments do
    optional(:operation).filled(:string).description("list | acknowledge")
    optional(:id).filled(:integer).description("acknowledge: the alert")
    optional(:field).filled(:string).description("list: Meta webhook field")
    optional(:all).filled(:bool).description("list: include acknowledged ones")
    optional(:limit).filled(:integer).description("list: default 25, max 100")
    instance_exec(&AuthenticatedTool::CONFIRM)
  end

  private

  def list(field: nil, all: false, limit: nil, **)
    scope = MetaAlert.includes(:acknowledged_by).newest_first
    scope = scope.unacknowledged unless all
    scope = scope.where(field: field) if field
    listing(:alerts, scope, limit: limit, narrow: "field") { |alert| present_meta_alert(alert) }
  end

  def acknowledge(id: nil, confirm: false, **)
    alert = find!(MetaAlert, id, noun: "alert")
    refuse!("Alert #{alert.id} was already acknowledged by #{alert.acknowledged_by&.name}") if alert.acknowledged?

    write(alert, confirm: confirm, action: "acknowledge") do
      alert.acknowledge!(by: current_user)
      nil
    end
  end
end
