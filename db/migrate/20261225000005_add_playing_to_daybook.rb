# Music and games in a person's day (DAYBOOK.md), from the accounts they link.
class AddPlayingToDaybook < ActiveRecord::Migration[8.1]
  def change
    change_table :daybook_settings, bulk: true do |t|
      t.string :steam_id        # null: no Steam account linked
      t.string :steam_name
      t.string :lastfm_name     # null: no Last.fm account linked
      t.datetime :lastfm_from   # nothing played before this is asked for
    end
    add_column :daybook_entries, :details, :string, array: true, null: false, default: []   # the songs of a stretch of music
  end
end
