# Where a person has been, as their own phone recorded it (LOCATIONS.md).
# This module is the only door, and it opens for one person: every read,
# write and deletion is of `person`'s own fixes, `person` being whose key is
# asking. RLS filters by realm, which does not tell one person in the house
# from another; this does.
#
# No agent has a capability that reads a fix. One thing is made from them,
# and only if their person turned it on: the daybook (DAYBOOK.md), which has
# names and times and no coordinates.
module Locations
  class Error < StandardError; end
  class Invalid < Error; end

  RECORD_ATTRIBUTES = %w[person fixes].freeze
  FIX_ATTRIBUTES = %w[at latitude longitude accuracy altitude speed course still].freeze
  BATCH_LIMIT = 500
  READ_LIMIT = 10_000
  FUTURE_SKEW = 5.minutes

  module_function

  # { person, fixes: [{ at, latitude, longitude, accuracy, altitude?, speed?, course?, still? }] }
  # `person` is whose the phone thinks it is: fixes gathered under one
  # person's key are not another's because the key changed. A fix already here
  # is nothing, so a phone that heard no answer sends again. One that will not
  # do is `refused` with why, and does not hold up the rest.
  # -> { recorded, refused: [{ index, reason }] }
  def record(attrs, person:, surface:)
    attrs = known!(attrs, RECORD_ATTRIBUTES)
    raise Invalid, "these are #{attrs['person'].inspect}'s, and this key is #{person.name}'s" unless attrs["person"] == person.name

    fixes = attrs["fixes"]
    raise Invalid, "fixes is a list of 1 to #{BATCH_LIMIT}" unless fixes.is_a?(Array) && fixes.size.between?(1, BATCH_LIMIT)

    refused = []
    now = Time.current
    rows = fixes.each_with_index.filter_map do |fix, index|
      row(fix, now).merge(id: ULID.generate, principal_id: person.id, surface: surface.to_s, realm: Current.clearance, created_at: now)
    rescue Invalid => e
      refused << { "index" => index, "reason" => e.message }
      nil
    end
    recorded = rows.any? ? LocationFix.insert_all(rows, unique_by: %i[principal_id at surface]).length : 0
    DaybookJob.perform_later(person.id, rows.pluck(:at).min.iso8601(3), surface.to_s) if recorded.positive?
    { "recorded" => recorded, "refused" => refused }
  end

  # A stretch of time, oldest first, and what there is in all.
  # -> { person, fixes, truncated, kept: { count, first, last } }
  def read(person:, from: nil, to: nil)
    fixes = between(person, from, to).order(:at).limit(READ_LIMIT + 1).to_a
    count, first, last = own(person).pick(Arel.sql("COUNT(*), MIN(at), MAX(at)"))
    { "person" => person.name, "fixes" => fixes.first(READ_LIMIT).map(&:as_json), "truncated" => fixes.size > READ_LIMIT,
      "kept" => { "count" => count, "first" => first&.utc&.iso8601, "last" => last&.utc&.iso8601 } }
  end

  # For good. The daybook keeps what it already made of them. -> { deleted }
  def delete(person:, from: nil, to: nil)
    fixes = between(person, from, to)
    LocationFix.transaction do
      Daybook.keep!(person, from: (time!(from, "from") if from), to: (time!(to, "to") if to))
      { "deleted" => fixes.delete_all }
    end
  end

  # ---- inside ---------------------------------------------------------------

  def own(person) = LocationFix.where(principal: person)

  # `from` is in it and `to` is not.
  def between(person, from, to)
    from = time!(from, "from") if from
    to = time!(to, "to") if to
    raise Invalid, "from must be before to" if from && to && from >= to

    own(person).where(at: from...to)
  end

  def row(fix, now)
    fix = known!(fix, FIX_ATTRIBUTES)
    at = time!(fix["at"], "at").floor(3)
    raise Invalid, "at is in the future" if at > now + FUTURE_SKEW

    { at: at, latitude: number!(fix, "latitude", -90..90), longitude: number!(fix, "longitude", -180..180),
      accuracy: number!(fix, "accuracy", 0..), altitude: number!(fix, "altitude", nil, optional: true),
      speed: number!(fix, "speed", 0.., optional: true), course: number!(fix, "course", 0..360, optional: true),
      still: fix["still"] == true }
  end

  def number!(fix, name, range, optional: false)
    value = fix[name]
    return if value.nil? && optional
    raise Invalid, "#{name} must be a number#{" in #{range}" if range}" unless value.is_a?(Numeric) && (range.nil? || range.cover?(value))

    value.to_f
  end

  def time!(value, name)
    raise Invalid, "#{name} must be an ISO 8601 time" unless value.is_a?(String)

    Time.iso8601(value)
  rescue ArgumentError
    raise Invalid, "#{name} must be an ISO 8601 time"
  end

  def known!(attrs, allowed)
    raise Invalid, "expected an object" unless attrs.is_a?(Hash)

    unknown = attrs.keys - allowed
    raise Invalid, "unknown attribute: #{unknown.join(', ')}" if unknown.any?

    attrs
  end
end
