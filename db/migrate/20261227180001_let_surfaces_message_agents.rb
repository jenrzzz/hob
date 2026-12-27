# A surface's news for an agent (SENTINEL.md, "News from a surface"): a
# plugin installation puts a note in an agent's inbox, signed with its own
# key, once a person has let it.
#
# surface_correspondents   which surface may write to which agent: a person
#                          adds the row (hob:surface:inbox); none is no
# agent_messages.ref       the surface's own name for a note, so one it sends
#                          an agent twice is kept once; an agent's note has none, and
#                          has a sentinel request, which a surface's has not
class LetSurfacesMessageAgents < ActiveRecord::Migration[8.1]
  def change
    create_table :surface_correspondents do |t|
      t.references :plugin, null: false, foreign_key: true, index: false
      t.references :agent, null: false, foreign_key: { to_table: :principals }
      t.timestamps
      t.index [ :plugin_id, :agent_id ], unique: true
    end

    add_column :agent_messages, :ref, :string
    add_index :agent_messages, [ :sender_id, :recipient_id, :ref ], unique: true, where: "ref IS NOT NULL"
    change_column_null :agent_messages, :sentinel_request_id, true
  end
end
