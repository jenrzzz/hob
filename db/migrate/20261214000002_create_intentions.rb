# Intentions (INTENTIONS.md): what a person said they would do or stop
# doing each week, what rides on it, and who is watching.
#
# intentions          the terms as first judged, and `amendments`: each
#                     change to them with the Monday it is in force from
# intention_verdicts  one per intention per week: what was measured, under
#                     which terms, and whether it was kept
class CreateIntentions < ActiveRecord::Migration[8.1]
  TABLES = %w[intentions intention_verdicts].freeze

  def up
    create_table :intentions, id: :string do |t|
      t.references :principal, null: false, foreign_key: true, index: false # whose intention
      t.string :name, null: false
      t.string :title, null: false
      t.string :direction, null: false                       # at_most, at_least
      t.decimal :threshold, null: false
      t.string :unit, null: false                            # hours, times, pages
      t.text :measure, null: false                           # how the judge finds the number, in words
      t.decimal :stake, null: false, default: 0              # what a broken week costs
      t.string :currency, null: false, default: "USD"
      t.text :reward
      t.string :witnesses, array: true, null: false, default: [] # principal names
      t.date :starts_on, null: false                         # a Monday: the first week judged
      t.date :ends_on                                        # the Monday it stops being judged from
      t.jsonb :amendments, null: false, default: []          # [{ from: a Monday, terms: { ... } }], oldest first
      t.string :realm, null: false
      t.references :created_by, foreign_key: { to_table: :principals }
      t.timestamps
      t.index [ :principal_id, :name ], unique: true
    end

    create_table :intention_verdicts, id: :string do |t|
      t.references :intention, null: false, type: :string, foreign_key: { on_delete: :cascade }, index: false
      t.date :week, null: false                              # the Monday the week began on
      t.decimal :value                                       # null: it could not be measured
      t.string :outcome, null: false                         # kept, broken, unmeasured
      t.jsonb :terms, null: false                            # direction, threshold, unit, stake, currency as judged
      t.decimal :stake_owed, null: false, default: 0
      t.string :stake_state, null: false, default: "none"    # none, logged, paid, burned
      t.text :evidence, null: false
      t.references :judged_by, null: false, foreign_key: { to_table: :principals }
      t.string :surface
      t.string :sentinel_request_id
      t.string :realm, null: false
      t.datetime :created_at, null: false
      t.index [ :intention_id, :week ], unique: true
    end

    TABLES.each do |table|
      execute <<~SQL
        ALTER TABLE #{table} ENABLE ROW LEVEL SECURITY;
        ALTER TABLE #{table} FORCE ROW LEVEL SECURITY;
        CREATE POLICY realm_visibility ON #{table}
          USING ((SELECT rank FROM realms WHERE slug = #{table}.realm) <= app_clearance_rank());
      SQL
    end
  end

  def down
    TABLES.reverse_each do |table|
      execute "DROP POLICY IF EXISTS realm_visibility ON #{table}"
      drop_table table
    end
  end
end
