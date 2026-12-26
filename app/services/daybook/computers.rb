module Daybook
  # The computers that tell hob which app their person is using (clients/desk),
  # and when no one is there. An app's name, and never a window's title, what
  # was typed, or a picture.
  module Computers
    CODE_TTL = 15.minutes
    CODE_LENGTH = 8
    CODE_LETTERS = "23456789ABCDEFGHJKMNPQRSTVWXYZ".chars.freeze # none that look alike
    NAME_LIMIT = 60
    HIDDEN_LIMIT = 100
    # Not recorded, whatever anyone's settings say. The helper does not send it either.
    NEVER = /brave/i
    # A computer that was offline catches up this far.
    LATEST = 7.days
    # One app in front for longer is more than one span, so that a line
    # corrected or taken out part way through one loses no more than this.
    SPAN = 10.minutes
    SHORTEST = 1.minute
    APPS = 20 # named of one stretch

    module_function

    # -> { code, expires_at }, to be typed on the computer.
    def invite(person)
      Computer.where(token_digest: nil, code_expires_at: ...Time.current).delete_all
      code = Array.new(CODE_LENGTH) { CODE_LETTERS.sample(random: SecureRandom) }.join
      computer = Computer.create!(principal: person, code_digest: ApiKey.digest(code), code_expires_at: CODE_TTL.from_now)
      { "code" => code.scan(/.{4}/).join("-"), "expires_at" => computer.code_expires_at.utc.iso8601 }
    end

    # The code, once, for a token. One paired under this name before is replaced.
    def pair(attrs)
      attrs = Daybook.known!(attrs, %w[code name platform])
      name = Daybook.text!(attrs["name"], "name", NAME_LIMIT)
      raise Invalid, "platform is one of #{Computer::PLATFORMS.join(', ')}" unless Computer::PLATFORMS.include?(attrs["platform"])

      token = "desk_#{SecureRandom.hex(24)}"
      Computer.transaction do
        computer = Computer.lock.find_by(code_digest: ApiKey.digest(attrs["code"].to_s.upcase.delete("^A-Z0-9")))
        raise Invalid, "that code is wrong, used, or too old: make another in the Hob app" unless computer&.code_expires_at&.future? && computer.principal.trusted?

        Computer.where(principal: computer.principal, name: name).where.not(id: computer.id).destroy_all
        computer.update!(name: name, platform: attrs["platform"], token_digest: ApiKey.digest(token), code_digest: nil, code_expires_at: nil)
      end
      { "token" => token, "name" => name }
    end

    def forget(id, person:, surface:)
      computer = Computer.paired.find_by(id: id, principal: person) or raise NotFound, "no such computer"
      computer.destroy!
      Presence.using!(person, computer.name, nil, now: Time.current, surface: surface)
      { "removed" => computer.id }
    end

    # What was in front between two times, in place of what was said of them
    # before, and `front`, what is now: nil when no one is there. With nothing
    # given, only the answer: whether to report at all, and what never to.
    def report(attrs, computer:, now: Time.current)
      attrs = Daybook.known!(attrs, %w[from to spans front])
      person = computer.principal
      computer.update_columns(last_seen_at: now)
      from, to, spans = window!(attrs, now) if attrs.any?
      front = Daybook.text!(attrs["front"], "front", ACTIVITY_LIMIT) if attrs["front"].present?

      DaybookSetting.transaction do
        setting = DaybookSetting.lock.find_by(principal: person)
        next { "wanted" => false, "hidden" => [], "browsing" => nil } if setting.nil?

        if from && setting.log
          floor = [ from, setting.log_from ].compact.max
          keep!(computer, floor, to, spans.reject { |span| hidden?(setting, span[:activity]) || span[:started_at] < floor }, now) if floor < to
        end
        if from && setting.presence && to > now - FUTURE_SKEW
          Presence.using!(person, computer.name, (front unless front && hidden?(setting, front)), now: now, surface: computer.surface)
        end
        { "wanted" => setting.log || setting.presence, "hidden" => setting.hidden_apps, "browsing" => Browsing.wanted(setting, now: now) }
      end
    end

    def hidden?(setting, app)
      app.match?(NEVER) || setting.hidden_apps.any? { |name| name.casecmp?(app) }
    end

    # Apps never to record. What was recorded of one newly named goes, and
    # out of the lines a person has corrected too.
    def hide!(person, added)
      names = added.map(&:downcase)
      ActivitySpan.where(principal: person, kind: "computer").where("lower(activity) IN (?)", names).delete_all
      entries = DaybookEntry.where(principal: person, kind: "computer")
      entries.settled.where("details <> '{}'").each do |entry|
        entry.update!(details: entry.details.reject { |detail| names.include?(detail.sub(/ \d+ min\z/, "").downcase) })
      end
      entries.distinct.pluck(:surface).each { |surface| lines!(person, surface, nil) }
    end

    def hidden!(names)
      raise Invalid, "hidden_apps is a list of at most #{HIDDEN_LIMIT} names" unless names.is_a?(Array) && names.size <= HIDDEN_LIMIT

      names.map { |name| Daybook.text!(name, "an app", ACTIVITY_LIMIT) }.uniq(&:downcase)
    end

    # ---- inside -------------------------------------------------------------

    def window!(attrs, now)
      from = Daybook.time!(attrs["from"], "from")
      to = Daybook.time!(attrs["to"], "to")
      raise Invalid, "from must be before to" if from >= to
      raise Invalid, "that is in the future: is this computer's clock right?" if to > now + FUTURE_SKEW
      raise Invalid, "from is more than #{LATEST.in_days.to_i} days ago" if from < now - LATEST
      raise Invalid, "spans is a list of at most #{SPANS_LIMIT}" unless attrs["spans"].is_a?(Array) && attrs["spans"].size <= SPANS_LIMIT

      spans = attrs["spans"].map { |span| Daybook.span!(span, "computer", from...to, now).then { |s| s.merge(ended_at: [ s[:ended_at], to ].min) } }
      [ from, to, spans.sort_by { |span| span[:started_at] } ]
    end

    def keep!(computer, from, to, spans, now)
      mine = ActivitySpan.where(principal_id: computer.principal_id, kind: "computer", surface: computer.surface)
      mine.where(started_at: from...to).delete_all
      mine.where(started_at: ...from).where("ended_at > ?", from).update_all(ended_at: from)

      # The app that was already in front is one span, not one a minute.
      first = spans.first
      going = mine.where(ended_at: from).order(:started_at).last if first && first[:started_at] == from
      if going && going.activity == first[:activity] && first[:ended_at] - going.started_at <= SPAN
        going.update!(ended_at: first[:ended_at])
        spans = spans.drop(1)
      end
      if spans.any?
        ActivitySpan.insert_all!(spans.map do |span|
          span.merge(id: ULID.generate, principal_id: computer.principal_id, kind: "computer", surface: computer.surface, realm: OWN_REALM, created_at: now)
        end)
      end
      lines!(computer.principal, computer.surface, from)
    end

    def lines!(person, surface, since)
      Daybook.stretches!(person, "computer", since, surface: surface) do |stretch|
        spent = stretch.group_by(&:activity).transform_values { |spans| spans.sum { |span| span.ended_at - span.started_at } }
        next if spent.values.sum < SHORTEST

        apps = spent.sort_by { |_, seconds| -seconds }.select.with_index { |(_, seconds), i| i.zero? || seconds >= SHORTEST }
        { activity: "using #{surface.delete_prefix('desk:')}", details: apps.first(APPS).map { |app, seconds| "#{app} #{[ (seconds / 60).round, 1 ].max} min" } }
      end
    end
  end
end
