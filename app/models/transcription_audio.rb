# A transcription's bytes, kept apart from its row so nothing but a download
# reads them, and dropped once the row is settled (TRANSCRIPTIONS.md).
class TranscriptionAudio < ApplicationRecord
  self.primary_key = :transcription_id

  belongs_to :transcription
end
