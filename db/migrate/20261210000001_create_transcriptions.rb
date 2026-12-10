# Transcriptions (TRANSCRIPTIONS.md): audio a surface hands over to be
# written down, queued for a GPU worker that leases it the way KAT's queue
# is leased, and what was done with the words afterwards (a newscast's note).
class CreateTranscriptions < ActiveRecord::Migration[8.1]
  ROLES = {
    "newscast-writer" => [ { "provider" => "anthropic", "model" => "claude-sonnet-5-5",
                             "params" => { "max_tokens" => 4_096 } },
                           { "provider" => "anthropic", "model" => "claude-haiku-4-5-20251001",
                             "params" => { "max_tokens" => 4_096 } } ]
  }.freeze

  def up
    create_table :transcriptions, id: :string do |t|
      t.string :realm, null: false
      t.references :principal, null: false, foreign_key: true, index: false
      t.string :surface
      t.string :kind, null: false
      t.string :ref, null: false
      t.string :title
      t.string :status, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.string :lease_token
      t.datetime :leased_at
      t.string :filename, null: false
      t.string :media_type, null: false
      t.bigint :audio_size, null: false
      t.float :duration
      t.string :language
      t.string :model
      t.text :text
      t.jsonb :segments, null: false, default: []
      t.jsonb :meta, null: false, default: {}
      t.jsonb :result, null: false, default: {}
      t.text :error
      t.text :followup_error
      t.datetime :completed_at
      t.timestamps

      t.index [ :realm, :kind, :ref ], unique: true
      t.index [ :status, :created_at ]
    end

    # The bytes, apart from the row, so listing and leasing never drag
    # megabytes of audio through a SELECT *. Gone once the row is settled.
    create_table :transcription_audios, id: false do |t|
      t.string :transcription_id, null: false, primary_key: true
      t.string :realm, null: false
      t.binary :bytes, null: false
    end
    add_foreign_key :transcription_audios, :transcriptions, on_delete: :cascade

    %w[transcriptions transcription_audios].each do |table|
      execute <<~SQL
        ALTER TABLE #{table} ENABLE ROW LEVEL SECURITY;
        ALTER TABLE #{table} FORCE ROW LEVEL SECURITY;
        CREATE POLICY realm_visibility ON #{table}
          USING ((SELECT rank FROM realms WHERE slug = #{table}.realm) <= app_clearance_rank());
      SQL
    end

    # Existing installations never run seeds again; new ones get the same
    # row from seeds.
    now = connection.quote(Time.current)
    ROLES.each do |role, chain|
      execute <<~SQL
        INSERT INTO model_roles (role, chain, created_at, updated_at)
        VALUES (#{connection.quote(role)}, #{connection.quote(chain.to_json)}, #{now}, #{now})
        ON CONFLICT (role) DO NOTHING
      SQL
    end
  end

  def down
    %w[transcription_audios transcriptions].each do |table|
      execute "DROP POLICY IF EXISTS realm_visibility ON #{table}"
      drop_table table
    end
  end
end
