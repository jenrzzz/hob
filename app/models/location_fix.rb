# One place a person's phone was, and when (LOCATIONS.md). Written, read and
# deleted only through Locations, which only ever reaches the caller's own.
class LocationFix < ApplicationRecord
  belongs_to :principal

  def as_json(*)
    { "at" => at.utc.iso8601(3), "latitude" => latitude, "longitude" => longitude, "accuracy" => accuracy,
      "altitude" => altitude, "speed" => speed, "course" => course, "still" => (true if still), "surface" => surface }.compact
  end
end
