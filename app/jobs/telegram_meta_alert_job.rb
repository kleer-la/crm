# Announces a WhatsApp Business Account notification on the team's Telegram chat.
class TelegramMetaAlertJob < ApplicationJob
  include TelegramFormatting

  queue_as :default

  ICONS = { "critical" => "🚨", "warning" => "⚠️", "info" => "ℹ️" }.freeze

  def perform(meta_alert)
    platform = PLATFORM_NAMES.fetch(meta_alert.platform, meta_alert.platform)
    url = Rails.application.routes.url_helpers.admin_meta_alerts_url(field: meta_alert.field)

    lines = [ "#{ICONS.fetch(meta_alert.severity, "⚠️")} #{h(platform)}: #{h(meta_alert.summary)}" ]
    lines << %(<a href="#{h(url)}">Ver alertas en el CRM</a>)
    TelegramNotifier.notify(lines.join("\n"))
  end
end
