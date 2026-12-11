# Friction reported by Claude while using the MCP server, triaged by admins.
class CreateMcpSuggestions < ActiveRecord::Migration[8.1]
  def change
    create_table :mcp_suggestions do |t|
      t.text :friction, null: false
      t.text :goal
      t.text :proposal
      t.string :tools
      t.string :status, null: false, default: "pending"
      t.text :resolution
      t.references :author, null: false, foreign_key: { to_table: :users }
      t.references :resolved_by, foreign_key: { to_table: :users }
      t.datetime :resolved_at
      t.timestamps
    end
    add_index :mcp_suggestions, :status
  end
end
