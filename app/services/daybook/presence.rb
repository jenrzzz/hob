module Daybook
  # Where a person is and what they are doing, told to situation
  # (SITUATION.md) as their phone reports it: home or away for the household,
  # a place they named for `personal`, how they are moving, what they are
  # listening to or playing, and the app in front of them. Never a coordinate, and of a private place, or one not named, only "away".
  module Presence
    # A phone that is still says nothing until it leaves, which can be a night.
    STILL_TTL = 12.hours
    MOVING_TTL = 30.minutes
    # A trail that arrives late says where they were, not where they are.
    LATE = 1.hour
    # Asked after every two minutes, so a song or a game outlives a few misses.
    PLAYING_TTL = 10.minutes
    # A computer reports every minute.
    USING_TTL = 5.minutes

    # How it knows its own word from anyone else's.
    REF = "daybook".freeze

    module_function

    def tell!(person, surface:, now: Time.current)
      fix = LocationFix.where(principal: person).order(:at).last
      return if fix.nil? || (!fix.still && fix.at < now - LATE) || fix.at < now - STILL_TTL

      by = Situation::Writer.new(principal: person, surface: surface, clearance: "intimate")
      place = Daybook.place_at(person, fix.latitude, fix.longitude)
      home = place&.home && !place.private
      # Passing by is not being there.
      named = place.name if place && fix.still && !home && !place.private
      # Until they have said which place is home, "away" would be a guess.
      known = Place.exists?(principal: person, home: true)
      ttl = fix.still ? STILL_TTL : MOVING_TTL
      say!(person, by, "location", "household", known && { "place" => home ? "home" : "away" }, fix.at, ttl)
      say!(person, by, "location", "personal", named && { "place" => named }, fix.at, ttl)
      say!(person, by, "activity", "personal", (doing = moving(person, fix)) && { "doing" => doing }, fix.at, MOVING_TTL)
    end

    # The song or the game going on now, or nil for none.
    def playing!(person, kind, title, now:, since: nil)
      by = Situation::Writer.new(principal: person, surface: Daybook::SURFACE, clearance: "intimate")
      say!(person, by, kind, "personal", title && { "title" => title }, now, PLAYING_TTL, since: since)
    end

    # The app in front of them on one computer, or nil when they are not at
    # it, which says nothing of another.
    def using!(person, machine, app, now:, surface:)
      return unless app || Situation.latest_rows(person, kind: "computer").any? { |row| row.value["machine"] == machine }

      by = Situation::Writer.new(principal: person, surface: surface, clearance: "intimate")
      say!(person, by, "computer", "personal", app && { "machine" => machine, "app" => app }, now, USING_TTL)
    end

    # Take back what this said, when a person turns it off.
    def hush!(person, surface:, kinds: %w[location activity music game computer])
      by = Situation::Writer.new(principal: person, surface: surface, clearance: "intimate")
      said = [ %w[location household], %w[location personal], %w[activity personal], %w[music personal], %w[game personal], %w[computer personal] ]
      said.select { |kind, _| kinds.include?(kind) }.each { |kind, realm| say!(person, by, kind, realm, nil, Time.current, nil) }
    end

    # Say it if it is news, or about to go stale. Nothing to say ends what
    # this said before, and nobody else's word.
    def say!(person, by, kind, realm, value, at, ttl, since: nil)
      said = Situation.latest_rows(person, kind: kind).find { |row| row.realm == realm }
      current = said if said && !said.tombstone? && said.expires_at > at
      return if said && said.observed_at > at && value

      if value.blank?
        return unless current && current.source["ref"] == REF

        ended = [ at, current.observed_at ].max
        return SituationObservation.create!(person: person, kind: kind, value: {}, realm: realm, basis: "sensed", source: Situation.source_for(by, ref: REF),
                                            observed_at: ended, expires_at: ended, ended_at: ended, ended_by: person)
      end
      same = current && current.value.slice(*value.keys) == value
      return if same && current.expires_at > at + (ttl / 2)

      since = same ? current.value["since"] : (since || at).utc.iso8601
      Situation.observe(person: person, by: by, observations: [ { "kind" => kind, "realm" => realm, "basis" => "sensed", "ref" => REF, "ttl" => ttl.to_i,
                                                                  "observed_at" => at.utc.iso8601(3), "value" => value.merge("since" => since) } ])
    end

    def moving(person, fix)
      return if fix.still

      span = ActivitySpan.where(principal: person, kind: "motion", ended_at: (fix.at - 5.minutes)..).order(:ended_at).last
      return span.activity if span
      return if fix.speed.nil? || fix.speed < 0.7

      fix.speed < Daybook::WALKING ? "walking" : "travelling"
    end
  end
end
