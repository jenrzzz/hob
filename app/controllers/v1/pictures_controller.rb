module V1
  # A picture one of a persona's own tools showed her, for the door she is
  # talking through to pass on (MELUZINA.md, "The Discord bridge"):
  #
  #   GET /v1/conversations/:conversation_id/pictures/:digest
  #   → { digest, media_type: "image/jpeg", size, data: <base64> }
  #
  # The digest is the handle: history labels each picture with it, and the
  # turn's conversation already keeps the bytes (Attachments, Blob), so
  # nothing more is stored to make this work. It names a picture only where
  # she was shown it, by a tool hob ran itself: not one from another
  # conversation, nor one somebody sent her, and only to the surface whose
  # conversation it is. What goes out is a clean copy (PictureCopy).
  class PicturesController < ApplicationController
    DIGEST = /\Asha256:[0-9a-f]{64}\z/

    def show
      conversation = Conversation.find_by!(id: params[:conversation_id], surface: Current.surface)
      blob = shown(conversation, params[:digest].to_s)
      return render json: { error: "no picture by that digest was shown by a tool in this conversation" }, status: :not_found if blob.nil?

      bytes = PictureCopy.of(blob.bytes)
      response.headers["Cache-Control"] = "no-store"
      render json: { digest: blob.digest, media_type: PictureCopy::MEDIA_TYPE, size: bytes.bytesize,
                     data: Base64.strict_encode64(bytes) }
    end

    private

    # The copy at or below the conversation's realm, which is the one its
    # node points at.
    def shown(conversation, digest)
      return nil unless digest.match?(DIGEST)

      attached = conversation.message_nodes.where(kind: "tool_result").where("meta->>'venue' = 'native'")
                             .where("attachments @> ?", JSON.generate([ { "digest" => digest } ]))
      return nil unless attached.exists?

      rank = Realm.rank_of(conversation.realm)
      Blob.where(digest: digest).to_a.find { |blob| Realm.rank_of(blob.realm) <= rank }
    end
  end
end
