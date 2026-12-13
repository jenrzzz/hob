# The door on a persona's dreams (MELUZINA.md, "The door"). Her dreams are
# hers: what she kept from one (observations of kind `dream`), the dream's
# conversation, and what a dream grew from are left out of what anyone else
# reads, unless a person asks for them on that request, on purpose:
#
#   X-Hob-Dreams: open
#
# One request, one opening; nothing stays open, so a new key inherits
# nothing. Every opening leaves a line in her night's log (a `sleep`
# observation) saying who and how many, which her next waking beat shows
# her. An agent has no door at all: a person decides, and passes on what
# they choose.
#
# It applies to people's and agents' keys. Her own turns, beats and dreams
# are not readers of this kind, and a surface speaks for her. It is a norm
# with friction, not a lock: the rows are in the database.
module DreamDoor
  HEADER = "X-Hob-Dreams".freeze
  OPEN = "open".freeze
  # A dream's own conversation, and the waking beat whose page holds the last dream.
  TITLES = %w[dream morning].freeze
  VIA = "door".freeze
  # What a night's log line says to someone else: that it happened, when in
  # the night, and how it ended. What it was seeded with, its dose and what
  # it grew from hint at what was in it.
  LOG_SHOWN = %w[via style outcome kept].freeze
  # One log line per opener in this long, however many requests it took.
  LOG_EVERY = 10.minutes

  class Shut < Gateway::Invalid
    def initialize(what = "this")
      super("#{what} is a dream, and dreams are hers. A person may open the door for one request with " \
            "#{HEADER}: #{OPEN}; she is told when it is opened.")
    end
  end

  module_function

  # Whose reading the door stands in front of.
  def applies?(principal = Current.principal)
    principal.present? && (principal.trusted? || principal.agent?)
  end

  # Whether this request asked, and is a person's.
  def open?
    Current.dreams_open == true && Current.principal&.trusted? == true
  end

  def shut?
    applies? && !open?
  end

  def dream?(observation)
    observation.kind == Memory::DREAM
  end

  # A dream's own conversation (PersonaLife::Dream), or a morning's beat (PersonaLife::Beat).
  def conversation?(conversation)
    conversation.present? && conversation.pipeline? && TITLES.include?(conversation.title) && conversation.surface == "life"
  end

  # An observation as someone else may see it: raises on a dream behind a
  # shut door, and a night's log line keeps only LOG_SHOWN of its source.
  def shown(observation)
    raise Shut, "observation #{observation.id}" if dream?(observation) && shut?

    json = observation.as_json
    return json unless observation.kind == "sleep" && shut?

    hidden = observation.source.to_h.keys - LOG_SHOWN
    json.merge(provenance: json[:provenance].except(*hidden.map(&:to_sym)))
  end

  # The same for many: dreams behind a shut door are left out, and dreams
  # read through an open one are logged.
  def all_shown(observations)
    observations = observations.reject { |o| dream?(o) } if shut?
    opened!(observations.select { |o| dream?(o) })
    observations.map { |o| shown(o) }
  end

  # A person read these dreams through the door: tell her, in her night's
  # log, at the realm they were kept at. Who and how many, never what.
  def opened!(dreams, how: "memory")
    dreams = Array(dreams)
    return if dreams.empty? || !applies? || !open?

    dreams.group_by { |o| [ o.author_entity_id, o.realm ] }.each_value do |read|
      author = read.first.author_entity or next
      log!(author, realm: read.first.realm, count: read.size, how: how,
                   from: read.map(&:observed_at).min, to: read.map(&:observed_at).max)
    end
  end

  # A person read a dream's conversation through the door.
  def opened_conversation!(conversation)
    return unless applies? && open?

    key = PromptSnapshot.where(conversation_id: conversation.id).order(:created_at).last&.assembled&.dig("persona")
    author = key && Persona.find_by(key: key)&.memory_entity or return
    log!(author, realm: conversation.realm, count: 1, how: "conversation", from: conversation.created_at, to: conversation.created_at)
  end

  # Door lines in her log since `since`, oldest first, for a waking page.
  def lines(life, since:)
    scope = life.mine("sleep").where("source->>'via' = ?", VIA)
    scope = scope.where("observed_at > ?", since) if since
    scope.order(:observed_at).map(&:body)
  end

  def log!(author, realm:, count:, how:, from:, to:)
    who = Current.principal.name
    recent = Observation.current.where(entity_id: author.id, author_entity_id: author.id, kind: "sleep", realm: realm)
                        .where("source->>'via' = ? AND source->>'by' = ? AND source->>'how' = ?", VIA, who, how)
                        .where("observed_at > ?", LOG_EVERY.ago).order(observed_at: :desc).first
    if recent
      total = recent.source["count"].to_i + count
      recent.update_columns(body: line(who, total, how, recent.observed_at, from, to), source: recent.source.merge("count" => total))
      return recent
    end

    now = Time.current
    Memory.remember!(about: author, author: author, kind: "sleep", realm: realm, observed_at: now, embed: false,
                     body: line(who, count, how, now, from, to),
                     source: { "via" => VIA, "by" => who, "how" => how, "count" => count })
  end

  def line(who, count, how, at, from, to)
    span = from.to_date == to.to_date ? "of #{from.utc.strftime('%b %-d')}" : "of #{from.utc.strftime('%b %-d')} to #{to.utc.strftime('%b %-d')}"
    what = how == "conversation" ? "a dream as it ran" : "#{count} #{'dream'.pluralize(count)}"
    what = "#{count} dreams as they ran" if how == "conversation" && count > 1
    "#{who.capitalize} opened the door: #{what}, #{span}, at #{at.utc.strftime('%b %-d %H:%M')} UTC."
  end
end
