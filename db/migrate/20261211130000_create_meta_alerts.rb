# WhatsApp Business Account notifications Meta sends to the webhook (quality,
# templates, account reviews...), kept so admins can review and acknowledge them.
class CreateMetaAlerts < ActiveRecord::Migration[8.1]
  def change
    create_table :meta_alerts do |t|
      t.string :platform, null: false, default: "whatsapp"
      t.string :field, null: false
      t.string :severity, null: false, default: "info"
      t.text :summary, null: false
      t.jsonb :payload, null: false, default: {}
      t.datetime :received_at, null: false
      t.datetime :acknowledged_at
      t.references :acknowledged_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :meta_alerts, :field
    add_index :meta_alerts, :received_at
  end
end
