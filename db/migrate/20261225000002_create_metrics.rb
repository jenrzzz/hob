# Metrics (METRICS.md): anything in the household that can be counted and
# that someone wants to go one way.
#
# metrics        what is counted: its unit, how a period's points become one
#                number, which way is better, and the target if there is one
# metric_points  one reading: a value at a time, and who reported it
class CreateMetrics < ActiveRecord::Migration[8.1]
  TABLES = %w[metrics metric_points].freeze

  def up
    create_table :metrics, id: :string do |t|
      t.string :name, null: false, index: { unique: true }
      t.string :title, null: false
      t.string :unit, null: false                            # USD, kWh, hours, lb
      t.text :measure, null: false                           # how the number is found, in words
      t.string :aggregate, null: false, default: "sum"       # sum, mean, last, min, max: a period's points as one number
      t.string :period, null: false, default: "week"         # day, week, month: the grain it is judged at
      t.string :better, null: false                          # lower, higher, near
      t.decimal :target                                      # the line a period's number is held to; null: only the trend
      t.decimal :tolerance, null: false, default: 0          # near: how far from target still counts
      t.references :principal, null: false, foreign_key: true, index: false # the person whose it is
      t.references :proposed_by, foreign_key: { to_table: :principals }, index: false
      t.string :sentinel_request_id
      t.datetime :retired_at                                 # no longer counted; its points stay
      t.string :realm, null: false
      t.timestamps
    end

    create_table :metric_points, id: :string do |t|
      t.references :metric, null: false, type: :string, foreign_key: { on_delete: :cascade }, index: false
      t.datetime :at, null: false                            # when the value was true
      t.decimal :value, null: false
      t.text :note
      t.text :source                                         # where the reporter read it
      t.references :written_by, null: false, foreign_key: { to_table: :principals }, index: false
      t.string :surface
      t.string :sentinel_request_id
      t.string :realm, null: false
      t.timestamps
      t.index [ :metric_id, :at ], unique: true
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
