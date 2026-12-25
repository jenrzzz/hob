# Somewhere a person stays (DAYBOOK.md): made the first time they do, and
# nameless until they name it. It has coordinates, so only they see it.
class Place < ApplicationRecord
  NAME_LIMIT = 80
  # What situation calls being at home or not; no place may pass for either.
  RESERVED = %w[away].freeze

  belongs_to :principal

  validates :name, length: { maximum: NAME_LIMIT }, exclusion: { in: ->(_) { RESERVED }, message: "can't be “away”" }, allow_nil: true
  validates :radius, numericality: { in: 30..1000 }

  before_create { self.id ||= ULID.generate }

  # What others may be told: its name, "home", "away" if it is private, or nothing.
  def label = private ? "away" : name || ("home" if home)

  def as_json(*)
    { "id" => id, "name" => name, "home" => home, "private" => private, "latitude" => latitude, "longitude" => longitude, "radius" => radius }
  end
end
