module Casts
  # The listener's own part of the show (CASTS.md, "The household"): who
  # they owe an answer, what the last show put to them and how it came out,
  # and a thing or two on today's list to be held to tomorrow. hob gathers
  # it when the script is written, for the person the cast names
  # (`household: { whose }`), at the episode's realm: the job's clearance is
  # the cast's, so nothing above it is there to be read.
  #
  # What the writer is given, and what the script keeps beside its lines:
  #   { "whose", "followed" => [{ ref, kind, label, outcome, said_on, ... }],
  #     "owed" => [{ ref, id, person, about, channel, age_days, how }],
  #     "todos" => [{ ref, id, title, list, flagged, due }] }
  # and, once written, "lines" (what the hosts say) and "said" (the people
  # and todos they named: [{ kind, id, label }]), which is what the next
  # show follows up on and what the next few leave alone.
  module Household
    OWED_KINDS = %w[unanswered_inbound owed_reply owed_action].freeze
    OWED = 3          # people offered to the writer, who names one or two
    TODOS = 4
    RIPE_DAYS = 30    # an answer this late is still an answer; older ones wait their turn
    MIN_AGE = 1.day   # this morning's text is not owed yet
    # Something the hosts named is followed up once, in the next show, and
    # then left alone for this many shows: a daily nag is not listened to.
    REST = 5
    HOW = { "unanswered_inbound" => "they wrote and have had no answer", "owed_reply" => "the listener owes them a reply",
            "owed_action" => "the listener owes them something" }.freeze

    module_function

    # -> the block, or nil when the cast has no household part, there is
    # nothing to say today, or it could not be gathered (the show goes out
    # without it, as it does without a theme).
    def gather(episode, now: Time.current)
      cast = episode.cast
      name = cast.household&.dig("whose")
      whose = name && Principal.find_by(name: name)
      return nil unless whose&.trusted?

      earlier = earlier(episode)
      resting = earlier.flat_map { |e| said(e) }.map { |s| [ s["kind"], s["id"] ] }.to_set
      block = { "whose" => name, "followed" => followed(earlier.find { |e| said(e).any? }),
                "owed" => owed(whose, resting, now), "todos" => todos(whose, resting, now) }
      block.values_at("followed", "owed", "todos").all?(&:empty?) ? nil : block
    rescue StandardError => e
      Rails.error.report(e, handled: true, severity: :warning, source: "hob.cast.household")
      nil
    end

    # The refs the writer may say it named: today's people and todos. What
    # was followed up is not named again.
    def nameable(block)
      (block["owed"] + block["todos"]).map { |item| item["ref"] }
    end

    # The block as the script keeps it: the hosts' lines, and which of
    # today's people and todos they said they named.
    def kept(block, lines, named)
      named = Array(named).map(&:to_s)
      said = block["owed"].select { |o| named.include?(o["ref"]) }.map { |o| { "kind" => "loop", "id" => o["id"], "label" => o["person"] } } +
             block["todos"].select { |t| named.include?(t["ref"]) }.map { |t| { "kind" => "todo", "id" => t["id"], "label" => t["title"] } }
      block.merge("lines" => lines, "said" => said)
    end

    # The shows before this one that were heard, newest first.
    def earlier(episode)
      episode.cast.episodes.ready.newest.where.not(id: episode.id).limit(REST).to_a
    end

    def said(episode)
      Array(episode.script.dig("household", "said"))
    end

    # How what the last show named came out. Only an outcome worth a line:
    # one that was dismissed, snoozed, or cannot be found is not mentioned.
    def followed(episode)
      return [] if episode.nil?

      on = (episode.published_at || episode.created_at).in_time_zone(zone).strftime("%A")
      said(episode).filter_map { |item| item["kind"] == "loop" ? followed_loop(item) : followed_todo(item) }
                   .each_with_index.map { |item, i| { "ref" => "f#{i + 1}", "said_on" => on }.merge(item) }
    end

    def followed_loop(item)
      loop = PeopleLoop.includes(:person).find_by(id: item["id"])
      return nil if loop.nil? || loop.state == "dismissed" || loop.snoozed?

      { "kind" => "person", "label" => loop.person&.display_name || item["label"],
        "outcome" => loop.state == "closed" ? "settled since" : "still open, #{days(loop.age_days)} now" }
    end

    def followed_todo(item)
      todo = Todos.find(item["id"])
      outcome = { "done" => "done", "dropped" => "dropped: decided against" }[todo["status"]] || "still open"
      { "kind" => "todo", "label" => todo["title"].to_s.truncate(200), "outcome" => outcome }
    rescue Todos::Error
      nil
    end

    # Who is owed: the ripe ones first, longest silence leading, then the
    # old ones, newest first. A loop the hosts named lately rests.
    def owed(whose, resting, now)
      loops = PeopleLoop.outstanding.where(principal: whose, kind: OWED_KINDS).where.not(person_id: nil)
                        .where("snoozed_until IS NULL OR snoozed_until <= ?", now).where(opened_at: ..(now - MIN_AGE))
                        .includes(:person).order(:opened_at).to_a
      loops.reject! { |loop| resting.include?([ "loop", loop.id ]) || loop.person.automated }
      ripe, old = loops.partition { |loop| loop.age_days(now) <= RIPE_DAYS }
      (ripe + old.reverse).first(OWED).each_with_index.map do |loop, i|
        { "ref" => "o#{i + 1}", "id" => loop.id, "person" => loop.person.display_name, "how" => HOW.fetch(loop.kind),
          "channel" => loop.channel, "about" => loop.summary.to_s.squish.truncate(300).presence,
          "age_days" => loop.age_days(now), "since" => loop.opened_at.in_time_zone(zone).strftime("%A, %B %-d") }.compact
      end
    end

    # What is on the listener's own list today: one-off todos that can be
    # done now and are due by tonight or flagged, the due ones first. A
    # backend that is away has nothing on it this morning.
    def todos(whose, resting, now)
      tonight = now.in_time_zone(zone).end_of_day.utc.iso8601
      found = Todos.backends.where(principal: whose).flat_map do |backend|
        common = { "backend" => backend.name, "actionable" => true, "repeats" => false, "limit" => 50 }
        Todos.list(common.merge("due_before" => tonight, "sort" => "due"))["todos"] + Todos.list(common.merge("flagged" => true))["todos"]
      rescue Todos::Error
        []
      end
      found = found.uniq { |todo| todo["id"] }.reject { |todo| resting.include?([ "todo", todo["id"] ]) }
      found = found.sort_by.with_index { |todo, i| [ todo["due_at"].present? ? 0 : 1, todo["due_at"].to_s, i ] }
      found.first(TODOS).each_with_index.map do |todo, i|
        { "ref" => "t#{i + 1}", "id" => todo["id"], "title" => todo["title"].to_s.squish.truncate(200),
          "list" => todo.dig("list", "name"), "flagged" => (true if todo["flagged"]), "due" => due(todo["due_at"], now) }.compact
      end
    end

    def due(at, now)
      return nil if at.blank?

      behind = (now.in_time_zone(zone).to_date - Time.iso8601(at).in_time_zone(zone).to_date).to_i
      behind.positive? ? "overdue by #{days(behind)}" : "today"
    end

    def days(count)
      count == 1 ? "a day" : "#{count} days"
    end

    def zone
      ActiveSupport::TimeZone[ENV["HOB_TIME_ZONE"].to_s] || ActiveSupport::TimeZone["UTC"]
    end
  end
end
