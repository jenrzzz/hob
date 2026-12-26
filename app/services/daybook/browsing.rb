module Daybook
  # The sites a person visits (DAYBOOK.md, "Browsing"), read from Firefox and
  # Safari's own history by the helper on their computers (clients/desk). A
  # site's name and the minute, and never an address, a title or a search.
  # Kept at `intimate`, for its person alone: `Daybook.read` never gives it.
  module Browsing
    KIND = "browsing".freeze
    BROWSERS = { "firefox" => "Firefox", "safari" => "Safari" }.freeze
    # A computer that was off, or a phone's visits that reach the Mac late, catch up this far.
    LATEST = 7.days
    VISITS_LIMIT = 5000
    SITE_LIMIT = 253
    HIDDEN_LIMIT = 500
    SITES = 50 # named of one stretch
    HOST = %r{\A(?:[a-z][a-z0-9+.-]*://)?(?:[^/@\s]*@)?(\[[0-9a-f:.]+\]|[a-z0-9_.-]+)(?=[:/?\#]|\z)}

    module_function

    # What a computer is told: from when, and which sites never to send. nil: nothing is wanted.
    def wanted(setting, now: Time.current)
      { "from" => floor(setting, now).utc.iso8601, "hidden" => setting.hidden_sites } if setting&.log && setting.browsing
    end

    # Every visit one browser still has between two times, in place of what it
    # said of them before: one deleted in the browser goes from here too. -> { kept }
    def report(attrs, computer:, now: Time.current)
      attrs = Daybook.known!(attrs, %w[browser from to visits])
      person = computer.principal
      raise Invalid, "browser is one of #{BROWSERS.keys.join(', ')}" unless BROWSERS.key?(attrs["browser"])

      from = Daybook.time!(attrs["from"], "from")
      to = Daybook.time!(attrs["to"], "to")
      raise Invalid, "from must be before to" if from >= to
      raise Invalid, "that is in the future: is this computer's clock right?" if to > now + FUTURE_SKEW

      visits = visits!(attrs["visits"])
      computer.update_columns(last_seen_at: now, browsed_at: now)
      DaybookSetting.transaction do
        setting = DaybookSetting.lock.find_by(principal: person)
        next { "kept" => 0 } unless wanted(setting, now: now)

        # Whole minutes only: part of one, at the start, is not all that was said of it.
        from = [ from, floor(setting, now) ].max
        from = from.beginning_of_minute + 1.minute unless from == from.beginning_of_minute
        visits = visits.select { |site, at| at >= from && at <= to && !hidden?(setting.hidden_sites, site) }
        { "kept" => keep!(person, "#{attrs['browser']}:#{computer.name}", from, to, visits, now) }
      end
    end

    # Sites never to keep, each with those under it. What was kept of them goes,
    # and out of the lines a person has corrected too.
    def hide!(person, added)
      visits = ActivitySpan.where(principal: person, kind: KIND)
      gone = visits.distinct.pluck(:activity).select { |site| hidden?(added, site) }
      visits.where(activity: gone).delete_all
      entries = DaybookEntry.where(principal: person, kind: KIND)
      entries.settled.where("details <> '{}'").each do |entry|
        entry.update!(details: entry.details.reject { |site| hidden?(added, site) })
      end
      entries.distinct.pluck(:surface).each { |surface| lines!(person, surface, nil) }
    end

    def hidden!(names)
      raise Invalid, "hidden_sites is a list of at most #{HIDDEN_LIMIT} sites" unless names.is_a?(Array) && names.size <= HIDDEN_LIMIT

      names.map { |name| site(name) or raise Invalid, "#{name.to_s.truncate(60).inspect} is not a site: give one like example.com" }.uniq
    end

    def hidden?(names, site) = names.any? { |name| site == name || site.end_with?(".#{name}") }

    # "https://www.Example.com/page" -> "example.com", or nil.
    def site(given)
      return unless given.is_a?(String) && given.length <= 2048

      given.strip.downcase[HOST, 1]&.delete_suffix(".")&.delete_prefix("www.")&.then { |host| host if host.length.between?(1, SITE_LIMIT) }
    end

    # ---- inside -------------------------------------------------------------

    def floor(setting, now) = [ now - LATEST, setting.browsing_from, setting.log_from ].compact.max

    # -> [ [ site, minute ] ]
    def visits!(given)
      raise Invalid, "visits is a list of at most #{VISITS_LIMIT}" unless given.is_a?(Array) && given.size <= VISITS_LIMIT

      given.filter_map do |visit|
        visit = Daybook.known!(visit, %w[site at])
        at = Daybook.time!(visit["at"], "at").beginning_of_minute
        name = site(visit["site"])
        [ name, at ] if name
      end.uniq
    end

    def keep!(person, surface, from, to, visits, now)
      # The browser still has what a person took out of the log.
      removed = DaybookEntry.where(principal: person, kind: KIND, surface: surface).where.not(removed_at: nil).where(ended_at: from..).pluck(:started_at, :ended_at)
      visits = visits.reject { |_, at| removed.any? { |began, ended| at >= began && at < ended } }

      mine = ActivitySpan.where(principal: person, kind: KIND, surface: surface, started_at: from..to)
      had = mine.pluck(:activity, :started_at, :id).to_h { |site, at, id| [ [ site, at ], id ] }
      added = visits.reject { |visit| had.key?(visit) }
      gone = had.except(*visits)
      return visits.size if added.empty? && gone.empty?

      mine.where(id: gone.values).delete_all
      if added.any?
        ActivitySpan.insert_all!(added.map do |site, at|
          { id: ULID.generate, principal_id: person.id, kind: KIND, activity: site, started_at: at, ended_at: at + 1.minute,
            surface: surface, realm: OWN_REALM, created_at: now }
        end)
      end
      lines!(person, surface, (added + gone.keys).map(&:last).min)
      visits.size
    end

    def lines!(person, surface, since)
      Daybook.stretches!(person, KIND, since, surface: surface, realm: OWN_REALM) do |stretch|
        sites = stretch.map(&:activity).tally.sort_by { |_, times| -times }.map(&:first)
        { activity: "browsing in #{BROWSERS.fetch(surface[/\A[^:]+/])}", details: sites.first(SITES) }
      end
    end
  end
end
