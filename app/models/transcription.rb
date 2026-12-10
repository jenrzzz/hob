# Audio a surface handed over to be written down (TRANSCRIPTIONS.md), and the
# lease a GPU worker holds on it while it does. The state machine is KAT's
# (kat doc/TRANSCRIPTION_WORKER_API.md) so one worker speaks to both:
#
#   pending ──lease──► leased ──submit──► completed | empty | failed
#      ▲                  │
#      └── reclaim / release / failed with attempts left
#
# `ref` is the surface's own name for the audio; the same ref twice is the
# same transcription, never a second job.
class Transcription < ApplicationRecord
  belongs_to :principal
  has_one :audio, class_name: "TranscriptionAudio", dependent: :delete

  STATUSES = %w[pending leased completed empty failed].freeze
  SETTLED = %w[completed empty failed].freeze
  LEASE_DURATION = 30.minutes
  MAX_ATTEMPTS = 3

  validates :kind, presence: true, length: { maximum: 40 }, format: { with: /\A[a-z][a-z0-9_-]*\z/ }
  validates :ref, presence: true, length: { maximum: 200 }
  validates :title, length: { maximum: 300 }
  validates :status, inclusion: { in: STATUSES }

  before_create { self.id ||= ULID.generate }

  scope :pending, -> { where(status: "pending") }
  scope :leased, -> { where(status: "leased") }
  scope :lease_expired, -> { leased.where(leased_at: ...LEASE_DURATION.ago) }

  def settled? = SETTLED.include?(status)
  def lease_expires_at = leased_at && leased_at + LEASE_DURATION

  def lease_held?(token)
    status == "leased" && lease_token.present? && token.present? &&
      ActiveSupport::SecurityUtils.secure_compare(lease_token, token.to_s) && leased_at > LEASE_DURATION.ago
  end
end
