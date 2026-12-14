# A guest's segment for one edition of a cast (Casts::Segments): recorded
# by an agent ahead of time, to be spliced into that edition's episode.
# One per guest per edition; handing over another replaces it. `guest` is
# the key in the cast's `guests` config; the audio is an AudioClip of kind
# "segment".
class CastSegment < ApplicationRecord
  belongs_to :cast

  validates :edition, presence: true, length: { maximum: 80 }
  validates :guest, presence: true, uniqueness: { scope: %i[cast_id edition] }
  validates :principal, :transcript, :audio_key, :realm, presence: true
  validates :audio_size, :duration_ms, numericality: { greater_than: 0 }

  before_create { self.id ||= ULID.generate }

  def clip
    AudioClip.lookup(realm: realm, key: audio_key)
  end

  def seconds
    duration_ms.to_f / 1000
  end

  def guest_name
    cast.guest(guest)&.dig("name") || guest
  end

  # Whether this edition's episode was already made (or is being made)
  # without it: "already made", or "pending" while there is still time.
  def episode_state
    episode = cast.episodes.find_by(edition: edition)
    episode && (episode.ready? || episode.in_hand?) ? "already made" : "pending"
  end
end
