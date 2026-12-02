class AddUserToMessages < ActiveRecord::Migration[8.1]
  def change
    add_reference :messages, :user, null: true, foreign_key: { on_delete: :nullify }
  end
end
