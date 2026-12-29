# A one-use address for an artifact's bytes (ARTIFACTS.md, "A file too big
# to pass through a model"): artifacts.upload is asked for like any other
# capability and answers with a URL; the file goes to that URL straight from
# disk. A row is what was agreed to (everything a publish takes but the
# content), who asked, and the digest of the token in the URL.
class CreateArtifactUploads < ActiveRecord::Migration[8.1]
  def up
    create_table :artifact_uploads, id: :string do |t|
      t.string :token_digest, null: false, index: { unique: true }
      t.jsonb :attrs, null: false, default: {}               # what the publish will be given, the bytes aside
      t.references :principal, null: false, foreign_key: true, index: false
      t.string :surface
      t.string :sentinel_request_id
      t.string :mission_id
      t.string :realm, null: false                           # the clearance it was asked at, and is published at
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.string :artifact_id                                  # what it became
      t.datetime :created_at, null: false
    end

    execute <<~SQL
      ALTER TABLE artifact_uploads ENABLE ROW LEVEL SECURITY;
      ALTER TABLE artifact_uploads FORCE ROW LEVEL SECURITY;
      CREATE POLICY realm_visibility ON artifact_uploads
        USING ((SELECT rank FROM realms WHERE slug = artifact_uploads.realm) <= app_clearance_rank());
    SQL
  end

  def down
    execute "DROP POLICY IF EXISTS realm_visibility ON artifact_uploads"
    drop_table :artifact_uploads
  end
end
