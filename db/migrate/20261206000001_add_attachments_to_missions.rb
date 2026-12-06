# Images a mission carries (a photo shared from the companion app): each
# { type: image, media_type, digest, size }, the bytes in Blob at the
# mission's realm, as a conversation node keeps them.
class AddAttachmentsToMissions < ActiveRecord::Migration[8.1]
  def change
    add_column :missions, :attachments, :jsonb, null: false, default: []
  end
end
