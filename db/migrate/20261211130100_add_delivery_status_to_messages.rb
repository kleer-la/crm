# Last WhatsApp delivery status Meta reported for an outbound message
# (sent, delivered, read, failed); the error of a failure goes in metadata.
class AddDeliveryStatusToMessages < ActiveRecord::Migration[8.1]
  def change
    add_column :messages, :delivery_status, :string
  end
end
