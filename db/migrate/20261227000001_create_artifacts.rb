# Artifacts (ARTIFACTS.md): what an agent made for a person to look at, and
# what the person said back.
#
# artifacts          the thing: its title, what kind it is, who made it and
#                    for whom, the version it is at, and where its review stands
# artifact_versions  every version's bytes, and who published it
# artifact_remarks   what was said about it: a comment, a redline, a reply,
#                    a verdict, each on the version it was made on
class CreateArtifacts < ActiveRecord::Migration[8.1]
  TABLES = %w[artifacts artifact_versions artifact_remarks].freeze

  def up
    create_table :artifacts, id: :string do |t|
      t.string :title, null: false
      t.string :kind, null: false                            # text, page, image, data: how it is shown and anchored
      t.text :description                                    # what it is and what the maker wants looked at
      t.integer :version, null: false, default: 0            # the current version
      t.string :status, null: false, default: "review"       # review, changes, accepted
      t.references :made_by, null: false, foreign_key: { to_table: :principals }, index: false
      t.string :surface
      t.references :reviewer, foreign_key: { to_table: :principals }, index: false # the person it is for; null: anyone
      t.references :decided_by, foreign_key: { to_table: :principals }, index: false
      t.datetime :decided_at
      t.text :links, array: true, null: false, default: []   # refs (RECORDS.md): the mission, thread or record it came from
      t.datetime :retracted_at                               # taken away by a person; purged or restored from the admin page
      t.references :retracted_by, foreign_key: { to_table: :principals }, index: false
      t.string :realm, null: false
      t.timestamps
      t.index [ :status, :updated_at ]
    end

    create_table :artifact_versions, id: :string do |t|
      t.references :artifact, null: false, type: :string, foreign_key: { on_delete: :cascade }, index: false
      t.integer :version, null: false
      t.string :media_type, null: false
      t.string :filename
      t.integer :size, null: false
      t.string :digest, null: false                          # sha256:...
      t.binary :bytes, null: false
      t.text :note                                           # what changed, in the maker's words
      t.references :made_by, null: false, foreign_key: { to_table: :principals }, index: false
      t.string :surface
      t.string :sentinel_request_id
      t.string :mission_id
      t.string :realm, null: false
      t.datetime :created_at, null: false
      t.index [ :artifact_id, :version ], unique: true
    end

    create_table :artifact_remarks, id: :string do |t|
      t.references :artifact, null: false, type: :string, foreign_key: { on_delete: :cascade }, index: false
      t.integer :version, null: false                        # the version it was made on
      t.string :parent_id                                    # the remark this answers; null: it opens a thread
      t.references :author, null: false, foreign_key: { to_table: :principals }, index: false
      t.string :surface
      t.text :body, null: false, default: ""
      t.jsonb :anchor                                        # where: a quote, a region, a cell; null: the whole thing
      t.text :suggestion                                     # a redline: what the quoted text should say instead
      t.string :verdict                                      # accepted, changes: this remark closed a review
      t.datetime :resolved_at
      t.references :resolved_by, foreign_key: { to_table: :principals }, index: false
      t.string :sentinel_request_id
      t.bigserial :seq, null: false                          # the cursor artifacts.remarks reads from
      t.string :realm, null: false
      t.datetime :created_at, null: false
      t.index [ :artifact_id, :seq ]
      t.index :parent_id
    end
    add_foreign_key :artifact_remarks, :artifact_remarks, column: :parent_id, on_delete: :cascade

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
