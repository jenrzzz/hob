# The computers a person has asked to report what they use on them
# (DAYBOOK.md, "Computers"). Each has a token of its own, which is no key: it
# reports, and opens nothing else.
class CreateComputers < ActiveRecord::Migration[8.1]
  def change
    create_table :computers do |t|
      t.references :principal, null: false, foreign_key: true
      t.string :name                                        # null: its code has not been used yet
      t.string :platform
      t.string :token_digest, index: { unique: true }
      t.string :code_digest, index: { unique: true }        # good once, until code_expires_at
      t.datetime :code_expires_at
      t.datetime :last_seen_at
      t.timestamps
      t.index [ :principal_id, :name ], unique: true
    end
    add_column :daybook_settings, :hidden_apps, :string, array: true, null: false, default: []   # never recorded
    add_column :daybook_entries, :surface, :string          # the computer a line is of
  end
end
