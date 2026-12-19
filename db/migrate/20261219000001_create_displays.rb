# The household's e-ink displays (DISPLAY.md): screens that show a frame at a
# time, readers that receive the post.
#
# displays        one device: what it is, its panel, its realm (the most
#                 private thing that may appear on it), how it is reached, and
#                 its rotation. Not realm-scoped: a display is a destination,
#                 not data, and an agent at any clearance may see that it is
#                 there. What is on it is realm-scoped below.
# display_boards  something worth showing, drawn at any size
# display_posts   what an agent or a person put up: on a screen, until it
#                 expires; in a reader's post, until it is delivered and aged out
# display_frames  a rendered image, for one display and one source (a board,
#                 a post, the setup screen), kept until the source changes
class CreateDisplays < ActiveRecord::Migration[8.1]
  def up
    create_table :displays, id: :string do |t|
      t.string :name, index: { unique: true }      # desk-trmnl; null while pending
      t.string :kind, null: false                   # trmnl | salver
      t.string :model, null: false                  # trmnl_og | xteink_x3 | xteink_x4 | xteink_x4c | xteink_x4pro
      t.string :roles, array: true, null: false, default: [] # screen, reader
      t.integer :width, null: false                 # the layout's width, before rotation
      t.integer :height, null: false
      t.integer :rotate, null: false, default: 0    # clockwise, after capture: 0 | 90 | 180 | 270
      t.integer :depth, null: false, default: 1
      t.string :realm, null: false, default: "household"
      t.references :owner, foreign_key: { to_table: :principals } # a person; null while pending
      t.string :token, null: false, index: { unique: true }       # the secret in the device's URLs and its Access-Token
      t.string :mac, index: { unique: true }        # trmnl: its ID header
      t.string :friendly_id, index: { unique: true } # trmnl: what its setup screen shows, to adopt it by
      t.string :status, null: false, default: "pending" # pending | active | revoked
      t.integer :max_sleep, null: false, default: 300
      t.jsonb :rotation, null: false, default: []   # [{ board, seconds, when: { days, from, to } }]
      t.integer :battery_mv
      t.integer :rssi
      t.string :firmware
      t.datetime :last_seen_at
      t.integer :last_sleep                         # what it was told on its last wake: when it will next ask
      t.jsonb :log, null: false, default: []        # trmnl: the firmware's own reports, last 50
      t.jsonb :config, null: false, default: {}
      t.timestamps
    end

    create_table :display_boards, id: :string do |t|
      t.string :name, null: false, index: { unique: true } # calendar, fleet
      t.string :kind, null: false                   # view | metrics | grafana | url | html | image
      t.references :owner, null: false, foreign_key: { to_table: :principals }
      t.string :realm, null: false
      t.jsonb :config, null: false, default: {}
      t.integer :stale_after, null: false, default: 600
      t.timestamps
    end

    create_table :display_posts, id: :string do |t|
      t.references :display, null: false, foreign_key: true, type: :string
      t.references :author, null: false, foreign_key: { to_table: :principals }
      t.string :realm, null: false                  # the clearance it was posted at
      t.string :role, null: false                   # screen | reader
      t.string :title, null: false
      t.jsonb :content, null: false                 # { markdown } | { html } | { image: { data, media_type } } | { url, text }
      t.string :priority, null: false, default: "interrupt" # interrupt | rotate
      t.datetime :until, null: false
      t.datetime :cleared_at
      t.string :sentinel_request_id
      t.timestamps
    end
    add_index :display_posts, [ :display_id, :role, :until ]

    create_table :display_frames, id: :string do |t|
      t.references :display, null: false, foreign_key: true, type: :string
      t.string :source, null: false                 # board:<id> | post:<id> | setup | reader
      t.string :source_digest, null: false          # of what was rendered: unchanged, not rendered again
      t.string :digest, null: false                 # of the bytes: the device's filename and ETag
      t.string :media_type, null: false
      t.binary :bytes, null: false
      t.string :title
      t.string :realm, null: false
      t.datetime :rendered_at, null: false
      t.datetime :served_at
      t.timestamps
    end
    add_index :display_frames, [ :display_id, :source ], unique: true

    execute <<~SQL
      ALTER TABLE display_boards ENABLE ROW LEVEL SECURITY;
      ALTER TABLE display_boards FORCE ROW LEVEL SECURITY;
      CREATE POLICY realm_visibility ON display_boards
        USING ((SELECT rank FROM realms WHERE slug = display_boards.realm) <= app_clearance_rank());
      ALTER TABLE display_posts ENABLE ROW LEVEL SECURITY;
      ALTER TABLE display_posts FORCE ROW LEVEL SECURITY;
      CREATE POLICY realm_visibility ON display_posts
        USING ((SELECT rank FROM realms WHERE slug = display_posts.realm) <= app_clearance_rank());
      ALTER TABLE display_frames ENABLE ROW LEVEL SECURITY;
      ALTER TABLE display_frames FORCE ROW LEVEL SECURITY;
      CREATE POLICY realm_visibility ON display_frames
        USING ((SELECT rank FROM realms WHERE slug = display_frames.realm) <= app_clearance_rank());
    SQL
  end

  def down
    %w[display_frames display_posts display_boards].each do |table|
      execute "DROP POLICY IF EXISTS realm_visibility ON #{table}"
    end
    drop_table :display_frames
    drop_table :display_posts
    drop_table :display_boards
    drop_table :displays
  end
end
