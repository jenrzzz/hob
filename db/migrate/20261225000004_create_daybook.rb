# A person's day, put together from what their phone reports (DAYBOOK.md).
#
# daybook_settings  what each person has turned on
# places            where they stay, named or not: only they see these
# activity_spans    moving, exercising and sleeping, as the phone reported them
# daybook_entries   the log itself: no coordinates, and what a granted agent reads
class CreateDaybook < ActiveRecord::Migration[8.1]
  TABLES = %w[daybook_settings places activity_spans daybook_entries].freeze

  def up
    # The phone was not going anywhere: it had been still for minutes.
    add_column :location_fixes, :still, :boolean, null: false, default: false

    create_table :daybook_settings do |t|
      t.references :principal, null: false, foreign_key: true, index: { unique: true }
      t.boolean :presence, null: false, default: false      # tell situation where they are and what they are doing
      t.boolean :log, null: false, default: false           # keep the daybook, and let granted agents read it
      t.datetime :log_from                                  # nothing before this is put together again
      t.string :realm, null: false
      t.timestamps
    end

    create_table :places, id: :string do |t|
      t.references :principal, null: false, foreign_key: true
      t.string :name                                        # null: somewhere they stay and have not named
      t.boolean :home, null: false, default: false
      t.boolean :private, null: false, default: false       # everyone else is told only "away"
      t.float :latitude, null: false
      t.float :longitude, null: false
      t.float :radius, null: false, default: 100            # metres
      t.string :realm, null: false
      t.timestamps
    end

    create_table :activity_spans, id: :string do |t|
      t.references :principal, null: false, foreign_key: true, index: false
      t.string :kind, null: false                           # motion, workout, sleep
      t.string :activity, null: false
      t.datetime :started_at, null: false
      t.datetime :ended_at, null: false
      t.float :distance                                     # metres
      t.string :surface, null: false
      t.string :realm, null: false
      t.datetime :created_at, null: false
      t.index [ :principal_id, :kind, :started_at ]
    end

    create_table :daybook_entries, id: :string do |t|
      t.references :principal, null: false, foreign_key: true, index: false
      t.string :kind, null: false                           # stay, trip, gap, workout, sleep
      t.datetime :started_at, null: false
      t.datetime :ended_at                                  # null: still going on
      t.references :place, type: :string, foreign_key: { on_delete: :nullify }
      t.string :label                                       # the place, as others may be told it
      t.string :activity
      t.float :distance
      t.datetime :edited_at                                 # a person's word: never put together again
      t.boolean :kept, null: false, default: false          # its trail was deleted: never put together again
      t.datetime :removed_at                                # taken out, its time left blank
      t.string :realm, null: false
      t.timestamps
      t.index [ :principal_id, :started_at ]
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
    remove_column :location_fixes, :still
  end
end
