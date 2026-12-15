# What a person said they would do each week, what rides on it, and how the
# weeks went (INTENTIONS.md).
#
# A person sets an intention and names its witnesses. Each week a witness
# finds the number and reports it; hob, not the witness, says whether the
# week was kept, by the terms that week was lived under. Terms get harder
# at once and easier only after DELAY_DAYS, and no verdict is ever changed.
#
# A broken week's stake is only written down (`stake_state: "logged"`):
# hob has no way to pay one yet.
module Intentions
  class Error < StandardError; end
  class Invalid < Error; end    # the caller's mistake
  class NotFound < Error; end

  # How long a loosening waits before the first week it covers.
  DELAY_DAYS = 7
  SET_ATTRIBUTES = %w[name title direction threshold unit measure stake currency reward witnesses forfeit_to arbiter starts_on ends_on realm].freeze
  CREATE_REQUIRED = %w[title direction threshold unit measure witnesses].freeze
  LIST_FILTERS = %w[whose ended verdicts].freeze
  VERDICT_ATTRIBUTES = %w[intention whose week value evidence].freeze
  VERDICTS_SHOWN = 4
  VERDICTS_LIMIT = 26

  # What the judge is asked each Monday (watch!).
  WATCH_NAME = "intentions.weekly"
  WATCH_TITLE = "Judge last week's intentions"
  WATCH_BRIEF = <<~BRIEF.squish
    A week just ended. Ask for intentions.list. For each intention marked `due` that names you as a witness, find last
    week's number exactly as its `measure` says, Monday to Sunday in the household's time zone, and report it with
    intentions.verdict: the number, and in `evidence` where it came from, day by day, so the person can check it. hob
    decides kept or broken; you only measure. If you cannot get the number, report `value: null` and say why. Never
    estimate, and never round in anyone's favor. Then post one line per verdict to the household board, thread
    "intentions", and tell the person how their week went in your own voice: plainly if it was broken, and warmly if
    it was kept.
  BRIEF

  module_function

  # Have hob queue the weekly judging for `judge` (SCHEDULES.md). Running it
  # again retimes or reassigns the same schedule. -> the Schedule
  def watch!(judge:, cron: "0 8 * * 1", time_zone: zone.tzinfo.name, realm: "household")
    schedule = Schedule.find_or_initialize_by(created_by: nil, name: WATCH_NAME)
    schedule.update!(assignee: judge, cron: cron, time_zone: time_zone, realm: realm, title: WATCH_TITLE, brief: WATCH_BRIEF,
                     description: "Each Monday: last week's intentions, measured and judged (INTENTIONS.md)", enabled: true)
    schedule
  end

  def zone
    ActiveSupport::TimeZone[ENV["HOB_TIME_ZONE"].to_s] || ActiveSupport::TimeZone["UTC"]
  end

  def today(now = Time.current)
    now.in_time_zone(zone).to_date
  end

  # The Monday of the week in progress.
  def this_week(now = Time.current)
    today(now).beginning_of_week(:monday)
  end

  # The first Monday a loosening asked for now can be in force from.
  def loosened_from(now = Time.current)
    earliest = today(now) + DELAY_DAYS
    earliest + ((1 - earliest.wday) % 7)
  end

  # -> { this_week, last_week, intentions: [{ ..., due, verdicts }] }
  def list(filters = {})
    filters = known!(filters, LIST_FILTERS, "filter")
    week = this_week
    shown = filters.key?("verdicts") ? filters["verdicts"].to_i.clamp(0, VERDICTS_LIMIT) : VERDICTS_SHOWN
    scope = Intention.includes(:principal).order(:name)
    scope = scope.where(principal: principal!(filters["whose"])) if filters["whose"].present?
    scope = scope.where("ends_on IS NULL OR ends_on > ?", week - 7) unless filters["ended"] == true

    intentions = scope.map do |intention|
      verdicts = intention.verdicts.includes(:judged_by).order(week: :desc).limit(shown).to_a
      intention.as_json_for_hob(week).merge(
        "due" => intention.judged?(week - 7) && !intention.verdicts.exists?(week: week - 7),
        "verdicts" => verdicts.map(&:as_json)
      )
    end
    { "this_week" => week.iso8601, "last_week" => (week - 7).iso8601, "intentions" => intentions }
  end

  # Make an intention, or change one by its name. `by` is the person whose
  # it is. -> { intention, created, in_force: { term => the Monday } }
  def set(attrs, by:)
    attrs = known!(attrs, SET_ATTRIBUTES, "attribute")
    raise Invalid, "an intention is a person's own to set; #{by&.name || 'nobody'} is not a person" unless by&.trusted?

    name = attrs["name"].to_s.strip
    raise Invalid, "name is required" if name.blank?

    intention = Intention.find_by(principal: by, name: name)
    intention ? amend(intention, attrs, by: by) : create(attrs.merge("name" => name), by: by)
  end

  # A witness reports the number for a week that is over; hob decides.
  # `value: null` says it could not be measured, which costs nothing.
  # -> { verdict, intention }
  def verdict(attrs, by:, surface: nil, request_id: nil)
    attrs = known!(attrs, VERDICT_ATTRIBUTES, "attribute")
    raise Invalid, "value is required: the number, or null when it could not be measured" unless attrs.key?("value")

    evidence = attrs["evidence"].to_s.strip
    raise Invalid, "evidence is required: where the number came from, or why there is none" if evidence.blank?

    now_week = this_week
    intention = find!(attrs["intention"], whose: attrs["whose"])
    week = attrs["week"].present? ? date!(attrs["week"], "week") : now_week - 7
    raise Invalid, "week is the Monday it began on; #{week.iso8601} is not a Monday" unless week.monday?
    raise Invalid, "the week of #{week.iso8601} is not over" unless week < now_week
    raise Invalid, "only the week just ended (#{(now_week - 7).iso8601}) can be judged" unless week == now_week - 7
    raise Invalid, "#{intention.name} is not judged for the week of #{week.iso8601}" unless intention.judged?(week)

    terms = intention.terms_for(week)
    raise Invalid, "#{by.name} is not a witness of #{intention.name}" unless terms["witnesses"].include?(by.name)
    raise Invalid, "the week of #{week.iso8601} is already judged" if intention.verdicts.exists?(week: week)

    value = attrs["value"].nil? ? nil : number!(attrs["value"], "value")
    outcome = outcome_of(value, terms)
    owed = outcome == "broken" ? terms["stake"] : 0.to_d
    payable = owed.positive? && terms["forfeit_to"].present? && Stakes.armed?
    made = intention.verdicts.create!(
      week: week, value: value, outcome: outcome, terms: terms.except("witnesses", "measure"),
      stake_owed: owed, stake_state: payable ? "owed" : (owed.positive? ? "logged" : "none"),
      stake_due_at: (Time.current + Stakes::GRACE if payable), evidence: evidence,
      judged_by: by, surface: surface, sentinel_request_id: request_id, realm: intention.realm
    )
    announce(intention, made, terms)
    { "verdict" => made.as_json, "intention" => intention.as_json_for_hob(now_week) }
  rescue ActiveRecord::RecordNotUnique
    raise Invalid, "the week of #{week.iso8601} is already judged"
  end

  def outcome_of(value, terms)
    return "unmeasured" if value.nil?

    kept = terms["direction"] == "at_most" ? value <= terms["threshold"] : value >= terms["threshold"]
    kept ? "kept" : "broken"
  end

  # One line a person can read on a lock screen.
  def sentence(intention, verdict)
    terms = verdict.terms
    line = "#{terms['direction'].tr('_', ' ')} #{number(terms['threshold'])} #{terms['unit']}"
    case verdict.outcome
    when "unmeasured" then "#{intention.title}: could not be measured for the week of #{verdict.week.iso8601}. Nothing is owed."
    when "kept" then "#{intention.title}: kept. #{number(verdict.value)} #{terms['unit']} (#{line})." \
                     "#{" Reward: #{intention.reward}" if intention.reward.present?}"
    else
      owed = if verdict.owed?
        " #{number(verdict.stake_owed)} #{terms['currency']} is owed, and is paid after #{verdict.stake_due_at.in_time_zone(zone).strftime('%A %H:%M')}" \
          "#{terms['arbiter'].present? ? " unless #{terms['arbiter']} waives it" : ''}."
      elsif verdict.stake_owed.positive?
        " #{number(verdict.stake_owed)} #{terms['currency']} is owed (logged, not paid)."
      else
        ""
      end
      "#{intention.title}: broken. #{number(verdict.value)} #{terms['unit']} (#{line}).#{owed}"
    end
  end

  # -- private ---------------------------------------------------------------

  def create(attrs, by:)
    missing = CREATE_REQUIRED.select { |key| attrs[key].blank? }
    raise Invalid, "a new intention needs #{missing.to_sentence}" if missing.any?

    week = this_week
    starts = attrs["starts_on"].present? ? date!(attrs["starts_on"], "starts_on") : first_full_week
    raise Invalid, "starts_on is a Monday, this week's (#{week.iso8601}) or later" unless starts.monday? && starts >= week

    ends = attrs["ends_on"].present? ? date!(attrs["ends_on"], "ends_on") : nil
    raise Invalid, "ends_on is a Monday after starts_on" if ends && !(ends.monday? && ends > starts)

    realm = attrs["realm"].presence || Current.clearance or raise Invalid, "realm is required"
    intention = Intention.new(
      principal: by, created_by: Current.principal || by, name: attrs["name"], title: attrs["title"].to_s.strip,
      direction: attrs["direction"], threshold: number!(attrs["threshold"], "threshold"), unit: attrs["unit"].to_s.strip,
      measure: attrs["measure"].to_s.strip, stake: attrs.key?("stake") ? number!(attrs["stake"], "stake") : 0,
      currency: attrs["currency"].presence || "USD", reward: attrs["reward"].presence,
      witnesses: witnesses!(attrs["witnesses"], by: by, realm: realm),
      forfeit_to: attrs.key?("forfeit_to") ? recipients!(attrs["forfeit_to"]) : [],
      arbiter: attrs["arbiter"].present? ? arbiter!(attrs["arbiter"], by: by, realm: realm) : nil,
      starts_on: starts, ends_on: ends, realm: realm
    )
    raise Invalid, intention.errors.full_messages.to_sentence unless intention.save

    { "intention" => intention.as_json_for_hob(week), "created" => true, "in_force" => {} }
  end

  def amend(intention, attrs, by:)
    %w[realm starts_on].each do |fixed|
      raise Invalid, "#{fixed} cannot be changed once an intention is set" if attrs.key?(fixed) && !same?(fixed, attrs[fixed], intention[fixed])
    end

    week = this_week
    later = loosened_from
    in_force = {}
    Intention.transaction do
      intention.lock!
      intention.settle!(week)
      now = intention.terms_for(week)
      amendments = intention.amendments.deep_dup
      turning = attrs.key?("direction") && attrs["direction"] != now["direction"]

      (Intention::TERMS & attrs.keys).each do |term|
        wanted = term_value(term, attrs[term], intention, by)
        # The latest word on a term replaces whatever was waiting for it.
        amendments.each { |a| a["terms"].delete(term) if Date.iso8601(a["from"]) > week }
        next if wanted == now[term]

        from = looser?(term, wanted, now, turning: turning) ? later : week
        slot = amendments.find { |a| a["from"] == from.iso8601 } || { "from" => from.iso8601, "terms" => {} }.tap { |a| amendments << a }
        slot["terms"][term] = wanted.is_a?(BigDecimal) ? wanted.to_s("F") : wanted
        in_force[term] = from.iso8601
      end

      intention.amendments = amendments.reject { |a| a["terms"].empty? }.sort_by { |a| a["from"] }
      intention.title = attrs["title"].to_s.strip if attrs.key?("title")
      intention.reward = attrs["reward"].presence if attrs.key?("reward")
      intention.ends_on = ends_on!(attrs["ends_on"], intention, later) if attrs.key?("ends_on")
      raise Invalid, intention.errors.full_messages.to_sentence unless intention.save
    end
    { "intention" => intention.as_json_for_hob(week), "created" => false, "in_force" => in_force }
  end

  # Stopping is a loosening too: it cannot come sooner than one would.
  def ends_on!(value, intention, later)
    ends = value.present? ? date!(value, "ends_on") : nil
    return ends if ends.nil? || (intention.ends_on && ends >= intention.ends_on)
    raise Invalid, "ends_on is a Monday" unless ends.monday?
    raise Invalid, "an intention can end no sooner than #{later.iso8601}, #{DELAY_DAYS} days out" if ends < later

    ends
  end

  def term_value(term, value, intention, by)
    case term
    when "threshold", "stake" then number!(value, term)
    when "witnesses" then witnesses!(value, by: by, realm: intention.realm)
    when "forfeit_to" then recipients!(value)
    when "arbiter" then value.present? ? arbiter!(value, by: by, realm: intention.realm) : nil
    when "direction"
      raise Invalid, "direction is one of #{Intention::DIRECTIONS.join(', ')}" unless Intention::DIRECTIONS.include?(value)

      value
    else
      text = value.to_s.strip
      raise Invalid, "#{term} can't be blank" if text.blank?

      text
    end
  end

  # Whether `wanted` lets the person off more than the terms in force
  # (`now`) do. A change hob cannot rank (another measure, another unit, the
  # direction itself, or a line moved while the direction turns) counts as
  # one. Under at_most the higher line is the easier one.
  def looser?(term, wanted, now, turning: false)
    case term
    when "stake" then wanted < now["stake"]
    when "witnesses" then (now["witnesses"] - wanted).any?
    # Naming where a stake goes for the first time arms it. After that any
    # other list is a way to a friendlier cause.
    when "forfeit_to" then now["forfeit_to"].present?
    # An arbiter is someone who can let the person off: gaining one waits.
    when "arbiter" then wanted.present?
    when "threshold"
      turning || (now["direction"] == "at_most" ? wanted > now["threshold"] : wanted < now["threshold"])
    else true
    end
  end

  def witnesses!(value, by:, realm:)
    names = Array(value).map { |n| n.to_s.strip.downcase }.reject(&:blank?).uniq.sort
    raise Invalid, "an intention needs a witness: someone else must report how the week went" if names.empty?
    raise Invalid, "#{by.name} cannot be their own witness" if names.include?(by.name)

    names.each do |name|
      witness = Principal.find_by(name: name) or raise Invalid, "no principal #{name}"
      next unless Realm.rank_of(witness.max_clearance) < Realm.rank_of(realm)

      raise Invalid, "#{name} is cleared for #{witness.max_clearance} and could not see a #{realm} intention; " \
                     "set it at #{witness.max_clearance}, or choose another witness"
    end
    names
  end

  def recipients!(value)
    names = Array(value).map { |n| n.to_s.strip.downcase }.reject(&:blank?).uniq.sort
    names.each do |name|
      recipient = StakeRecipient.find_by(name: name) or raise Invalid, "no stake recipient #{name}"
      raise Invalid, "#{name} is disabled" unless recipient.enabled?
    end
    names
  end

  def arbiter!(value, by:, realm:)
    name = value.to_s.strip.downcase
    raise Invalid, "#{by.name} cannot be their own arbiter" if name == by.name

    arbiter = Principal.find_by(name: name) or raise Invalid, "no principal #{name}"
    if Realm.rank_of(arbiter.max_clearance) < Realm.rank_of(realm)
      raise Invalid, "#{name} is cleared for #{arbiter.max_clearance} and could not see a #{realm} intention"
    end

    name
  end

  def find!(ref, whose: nil)
    raise Invalid, "intention is required: its name or id" if ref.blank?

    scope = Intention.where(id: ref.to_s).or(Intention.where(name: ref.to_s))
    scope = scope.where(principal: principal!(whose)) if whose.present?
    found = scope.to_a
    raise NotFound, "no intention #{ref}" if found.empty?
    raise Invalid, "#{ref} names #{found.size} intentions; say whose" if found.size > 1

    found.first.settle!(this_week)
  end

  def principal!(name)
    Principal.find_by(name: name.to_s.strip.downcase) or raise NotFound, "no principal #{name}"
  end

  def first_full_week
    day = today
    day.monday? ? day : day.next_occurring(:monday)
  end

  def announce(intention, verdict, terms)
    title = "hob: #{intention.principal.name}, #{verdict.outcome}"
    body = sentence(intention, verdict)
    heard = [ intention.principal.name, terms["arbiter"] ].compact + terms["witnesses"] - [ verdict.judged_by.name ]
    Principal.where(name: heard).find_each do |principal|
      Notify.principal(principal, title: title, body: body, tags: verdict.outcome == "kept" ? "white_check_mark" : "rotating_light")
    end
  end

  def same?(field, given, kept)
    field == "starts_on" ? date!(given, field) == kept : given.to_s == kept.to_s
  end

  def number(value)
    value = value.to_d
    value.frac.zero? ? value.to_i.to_s : value.to_s("F")
  end

  def number!(value, label)
    raise Invalid, "#{label} is a number, got #{value.inspect}" unless value.is_a?(Numeric) || value.to_s.match?(/\A\d+(\.\d+)?\z/)

    number = value.to_s.to_d
    raise Invalid, "#{label} can't be negative" if number.negative?

    number
  end

  def date!(value, label)
    Date.iso8601(value.to_s)
  rescue ArgumentError
    raise Invalid, "#{label} is a date (YYYY-MM-DD), got #{value.inspect}"
  end

  def known!(attrs, allowed, what)
    attrs = (attrs || {}).to_h.stringify_keys
    unknown = attrs.keys - allowed
    raise Invalid, "unknown #{what} #{unknown.join(', ')}; known: #{allowed.join(', ')}" if unknown.any?

    attrs
  end
end
