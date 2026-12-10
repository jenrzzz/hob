# What a transcription's words are for (TRANSCRIPTIONS.md): a model call and
# a write somewhere, which never belong in the worker's request. Runs at the
# row's realm as whoever handed the audio over, so the note lands where that
# person's key could have put it. A failure stays on the row
# (followup_error); a person retries it with POST /v1/transcriptions/:id/followup.
class TranscriptionFollowupJob < ApplicationJob
  queue_as :default

  def perform(transcription_id)
    top = Realm.order(rank: :desc).pick(:slug)
    row = Clearance.with(top) { Transcription.find_by(id: transcription_id) } or return
    return unless row.status == "completed"

    Clearance.with(row.realm) do
      Current.set(principal: row.principal, clearance: row.realm, surface: row.surface.presence || "transcription") do
        Transcriptions.followup!(row)
      end
    end
  end
end
