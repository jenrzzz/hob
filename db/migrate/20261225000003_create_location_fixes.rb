# Where a person's own phone has been (LOCATIONS.md): one row a fix, written
# by their own key and read by no one else.
class CreateLocationFixes < ActiveRecord::Migration[8.1]
  def up
    create_table :location_fixes, id: :string do |t|
      t.references :principal, null: false, foreign_key: true, index: false # whose phone, and the only reader
      t.datetime :at, null: false
      t.float :latitude, null: false
      t.float :longitude, null: false
      t.float :accuracy, null: false                         # metres: the true place is probably this near
      t.float :altitude                                      # metres above the sea
      t.float :speed                                         # metres a second
      t.float :course                                        # degrees from true north
      t.string :surface, null: false                         # the key's: which phone
      t.string :realm, null: false
      t.datetime :created_at, null: false
      t.index [ :principal_id, :at, :surface ], unique: true
    end

    execute <<~SQL
      ALTER TABLE location_fixes ENABLE ROW LEVEL SECURITY;
      ALTER TABLE location_fixes FORCE ROW LEVEL SECURITY;
      CREATE POLICY realm_visibility ON location_fixes
        USING ((SELECT rank FROM realms WHERE slug = location_fixes.realm) <= app_clearance_rank());
    SQL
  end

  def down
    execute "DROP POLICY IF EXISTS realm_visibility ON location_fixes"
    drop_table :location_fixes
  end
end
