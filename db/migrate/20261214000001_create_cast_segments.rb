# Guest segments (Casts::Segments): an agent's own recorded piece for one
# edition of a cast, handed over ahead of time. The audio is an AudioClip of
# kind "segment"; this row says whose it is and what it says.
class CreateCastSegments < ActiveRecord::Migration[8.1]
  def up
    create_table :cast_segments, id: :string do |t|
      t.references :cast, type: :string, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :edition, null: false
      t.string :guest, null: false
      t.string :principal, null: false
      t.string :headline
      t.text :transcript, null: false
      t.string :audio_key, null: false
      t.integer :audio_size, null: false
      t.integer :duration_ms, null: false
      t.string :realm, null: false
      t.timestamps

      t.index [ :cast_id, :edition, :guest ], unique: true
    end

    execute <<~SQL
      ALTER TABLE cast_segments ENABLE ROW LEVEL SECURITY;
      ALTER TABLE cast_segments FORCE ROW LEVEL SECURITY;
      CREATE POLICY realm_visibility ON cast_segments
        USING ((SELECT rank FROM realms WHERE slug = cast_segments.realm) <= app_clearance_rank());
    SQL
  end

  def down
    execute "DROP POLICY IF EXISTS realm_visibility ON cast_segments"
    drop_table :cast_segments
  end
end
