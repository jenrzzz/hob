# Stakes (INTENTIONS.md, "The stake"): where a broken week's money goes,
# who may let one off, and what became of each.
#
# stake_recipients    a committee's donation form: where a stake is paid
# intentions          `forfeit_to` (recipient names) and `arbiter` (who may
#                     waive a disputed stake) join the terms
# intention_verdicts  when the stake falls due, the dispute, the payment
# browse_sessions     `secret_fields`: what hob typed into the tab that must
#                     never be read back out of it
class CreateStakes < ActiveRecord::Migration[8.1]
  def up
    create_table :stake_recipients, id: :string do |t|
      t.string :name, null: false
      t.string :title, null: false
      t.string :url, null: false                             # the donation form
      t.string :domains, array: true, null: false, default: [] # where the visit may go and the card may be typed
      t.text :note
      t.decimal :yearly_cap                                  # the most it is paid in a calendar year; null: no limit
      t.boolean :enabled, null: false, default: true
      t.string :realm, null: false
      t.references :created_by, foreign_key: { to_table: :principals }
      t.timestamps
      t.index :name, unique: true
    end
    execute <<~SQL
      ALTER TABLE stake_recipients ENABLE ROW LEVEL SECURITY;
      ALTER TABLE stake_recipients FORCE ROW LEVEL SECURITY;
      CREATE POLICY realm_visibility ON stake_recipients
        USING ((SELECT rank FROM realms WHERE slug = stake_recipients.realm) <= app_clearance_rank());
    SQL

    change_table :intentions, bulk: true do |t|
      t.string :forfeit_to, array: true, null: false, default: []
      t.string :arbiter
    end

    change_table :intention_verdicts, bulk: true do |t|
      t.datetime :stake_due_at                               # when it may be paid: the end of the grace, or of a dispute
      t.datetime :disputed_at
      t.text :dispute                                        # the person's case
      t.string :ruling                                       # waived, upheld
      t.text :ruling_reason
      t.string :ruled_by
      t.string :stake_recipient                              # who it was paid to
      t.jsonb :stake_receipt                                 # what the form said when it took the money
      t.jsonb :stake_attempts, null: false, default: []      # [{ at, recipient, by, error }]
      t.string :stake_mission_id                             # the payment mission now out
      t.datetime :stake_settled_at
      t.index :stake_state
    end

    add_column :browse_sessions, :secret_fields, :string, array: true, null: false, default: []
    add_column :browse_sessions, :purpose, :string           # "stake:<verdict id>": what a session with secrets is bound to
  end

  def down
    remove_column :browse_sessions, :purpose
    remove_column :browse_sessions, :secret_fields
    change_table :intention_verdicts, bulk: true do |t|
      t.remove :stake_due_at, :disputed_at, :dispute, :ruling, :ruling_reason, :ruled_by, :stake_recipient, :stake_receipt,
               :stake_attempts, :stake_mission_id, :stake_settled_at
    end
    change_table :intentions, bulk: true do |t|
      t.remove :forfeit_to, :arbiter
    end
    execute "DROP POLICY IF EXISTS realm_visibility ON stake_recipients"
    drop_table :stake_recipients
  end
end
