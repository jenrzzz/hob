# One line of a person's day (DAYBOOK.md): somewhere they stayed, how they
# got from there, a workout, a night's sleep, music, a game, time at a computer, browsing, or a stretch nothing is
# known of. It holds no coordinates: its place is a row only the person can see,
# and `label` is what anyone else is told.
class DaybookEntry < ApplicationRecord
  # Put together from the trail, in one line with no overlaps; the rest lie alongside.
  TRACK = %w[stay trip gap].freeze
  KINDS = (TRACK + %w[workout sleep music game computer browsing]).freeze
  TOLD = (KINDS - %w[browsing]).freeze # to anyone but its person
  UNNAMED = "somewhere unnamed".freeze

  belongs_to :principal
  belongs_to :place, optional: true

  before_create { self.id ||= ULID.generate }

  scope :shown, -> { where(removed_at: nil) }
  scope :derived, -> { where(edited_at: nil, removed_at: nil, kept: false) }
  scope :settled, -> { where.not(edited_at: nil).or(where.not(removed_at: nil)).or(where(kept: true)) }

  def minutes(now = Time.current) = (((ended_at || now) - started_at) / 60).round

  # As an agent reads it.
  def as_json(*)
    { "kind" => kind, "from" => started_at.utc.iso8601, "to" => ended_at&.utc&.iso8601, "ongoing" => (true if ended_at.nil?),
      "minutes" => minutes, "place" => (label || UNNAMED if kind == "stay"), "activity" => activity, "details" => details.presence,
      "distance_m" => distance&.round, "corrected" => (true if edited_at) }.compact
  end
end
