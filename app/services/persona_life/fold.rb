class PersonaLife
  # The fold (MELUZINA.md, "The fold"): what a persona keeps of her home
  # conversation once it has left living presence. Nothing else writes her
  # memory of a conversation for her; without it, what she did not `remember`
  # herself is gone when it scrolls out of the history window.
  #
  # A stretch is folded when the home has been quiet for `quiet_hours` (the
  # visit is over), or, mid-visit, when what is unfolded has outgrown her
  # history window (the part that scrolled out goes, the window stays live).
  # Her history is never touched: the fold only adds memory. One completion
  # under her persona and the fold's instruction reads the stretch and returns
  # a few memories and where things stand; they are kept as observations she
  # authors, `kept` and `where_things_stand`, at the home's realm, citing the
  # conversation and the last node read.
  #
  # That citation is the fold's own bookmark: every fold writes a
  # `where_things_stand` with `source.via: fold`, and the newest one's node
  # is where the next fold starts. No other state is kept.
  #
  # A person can also call a visit over by hand (`run!(close: true)`, the
  # `hob:persona:fold` task): everything unfolded is folded now, however
  # recently it was said, and a note of theirs on how the stretch is to be
  # kept (`guidance`) is read with it, for that one fold.
  #
  #   life.fold: { "instruction" => "...", "about" => "principal:jenner", "quiet_hours" => 6,
  #                "log" => "a-collection" }   # a room's words, verbatim, beside what she kept (LOG_PASSAGE)
  #
  # Her rooms (`life.rooms`, MELUZINA.md, "Rooms") are folded the same way,
  # each by itself: a room has its own bookmark and its own where-things-stand
  # (`source.room`), so a world she is in the middle of never replaces where
  # her everyday talk was left, and the page says which room the stretch is
  # from, since a memory comes back with no room on it.
  class Fold
    OPTIONS = %w[instruction about quiet_hours log].freeze
    # A room's words as they were said, kept beside what she made of them:
    # `log` names a record collection, and each stretch of a room that is
    # folded is also written there in passages of about LOG_PASSAGE
    # characters, none spanning a LOG_GAP of quiet. A corpus tool over that
    # collection (CorpusTools) is how she quotes a room exactly. Her home is
    # not logged: it is her everyday talk, and what she keeps of it is hers.
    LOG_PASSAGE = 1800
    LOG_GAP = 3.hours
    DEFAULT_QUIET_HOURS = 6
    # Mid-visit, only what has left her history window is folded: the
    # window is about 8,000 tokens (Assembly::Pipeline's history stage), near
    # 32,000 characters, so that much of the newest talk is left live and a
    # fold waits until half as much again is unfolded. Folding lines she can
    # still read would spend her recall on a gist of what is in front of her.
    LIVE = 32_000
    OVERFLOW = 48_000
    # Characters one fold reads; a longer backlog takes several folds.
    CHUNK = 60_000
    LINE_MAX = 2_000
    KEPT_MAX = 6
    MEMORY_MAX = 700
    STAND_MAX = 900
    ALREADY_SHOWN = 14
    KEPT = "kept".freeze
    STAND = "where_things_stand".freeze
    VIA = "fold".freeze
    # After a fold that failed, how long before the next try.
    RETRY_AFTER = 3.hours
    # Kinds of her own notes that are her life's, not her memory of someone.
    LIFE_KINDS = %w[diary mood chew].freeze

    SCHEMA = {
      "type" => "object",
      "properties" => {
        "kept" => {
          # No maxItems: structured outputs refuse it. keep! holds the limit.
          "type" => "array",
          "description" => "The memories worth keeping from this stretch, oldest first. Usually one to three, " \
                           "never more than #{KEPT_MAX}; a quiet stretch may keep none.",
          "items" => { "type" => "string", "description" => "One memory, in your own first person, a few sentences." }
        },
        "where_things_stand" => {
          "type" => "string",
          "description" => "Where things were left, present tense, your first person, two or three sentences. " \
                           "It replaces the last one whole."
        }
      },
      "required" => %w[kept where_things_stand],
      # Anthropic refuses a structured-output schema whose objects do not say so.
      "additionalProperties" => false
    }.freeze

    Result = Struct.new(:kept, :stand, :through, :nodes, keyword_init: true)

    # Checks `life.fold`. -> problems, empty when it reads.
    def self.problems(config)
      return [] if config.nil?
      return [ "life.fold is an object" ] unless config.is_a?(Hash)

      config = config.stringify_keys
      return [] if config.empty?

      unknown = config.keys - OPTIONS
      hours = config["quiet_hours"]
      [
        ("life.fold has unknown keys: #{unknown.join(', ')}" if unknown.any?),
        ("life.fold.instruction is required" if config["instruction"].blank?),
        ("life.fold.about is principal:<name> or persona:<key>" unless config["about"].nil? || config["about"].to_s.match?(Assembly::Counterpart::REF)),
        ("life.fold.quiet_hours is a whole number from 1 to 168" unless hours.nil? || (hours.is_a?(Integer) && hours.between?(1, 168))),
        ("life.fold.log is a record collection's name" unless config["log"].nil? || config["log"].to_s.match?(RecordCollection::NAME_FORMAT))
      ].compact
    end

    # One fold for her home and one for each of her rooms, home first.
    def self.all(life, now: Time.current)
      [ new(life, now: now) ] + life.rooms.map { |room| new(life, now: now, room: room) }
    end

    # room: one of her rooms (a Conversation), folded in place of her home.
    def initialize(life, now: Time.current, room: nil)
      @life = life
      @persona = life.persona
      @config = life.config["fold"].to_h.stringify_keys
      @now = now
      @room = room
    end

    def configured?
      @config["instruction"].present? && home.present?
    end

    def room?
      @room.present?
    end

    # Is there a stretch to fold now? Read above her life's realm, as the
    # whisper gate is: the home is usually higher than her life.
    def due?
      configured? && !resting? && @life.at_home { stretch.any? }
    end

    # Fold one stretch. -> Result, or nil when there was nothing to fold or
    # the model did not answer in the shape asked (tried again later).
    # close: the visit is called over now, so the stretch is whatever is
    # unfolded, quiet or not. guidance: a note on this stretch, for this fold.
    def run!(close: false, guidance: nil)
      return nil unless configured?

      @life.at_home do
        Current.set(surface: "fold") do
          nodes = close ? chunk(unfolded) : stretch
          next nil if nodes.empty?

          answer = ask(nodes, guidance: guidance)
          if answer.nil?
            Rails.cache.write(rest_key, true, expires_in: RETRY_AFTER)
            Rails.logger.warn("fold #{@persona.key}: no answer in the shape asked; resting #{RETRY_AFTER.inspect}")
            next nil
          end

          keep!(nodes, answer).tap { log!(nodes) }
        end
      end
    end

    # The stretch as passages for the log: [{ data, observed_at, source }].
    def passages(nodes)
      nodes.slice_when { |a, b| b.created_at - a.created_at > LOG_GAP }.flat_map do |sitting|
        packed = sitting.each_with_object([]) do |node, out|
          said = said(node)
          out << { nodes: [], size: 0 } if out.empty? || (out.last[:size].positive? && out.last[:size] + said.length > LOG_PASSAGE)
          out.last[:nodes] << node
          out.last[:size] += said.length
        end
        packed.map { |passage| passage(passage[:nodes]) }
      end
    end

    # The text nodes not folded yet that are ready to be: all of them once
    # the home is quiet, else the oldest part of a stretch that has outgrown
    # the window. Oldest first, at most CHUNK characters.
    def stretch
      pending = unfolded
      return [] if pending.empty?

      ready = if pending.last.created_at <= @now - quiet
        pending
      elsif size(pending) > OVERFLOW
        leaving(pending)
      else
        []
      end
      chunk(ready)
    end

    private

    def quiet
      (@config["quiet_hours"] || DEFAULT_QUIET_HOURS).to_i.hours
    end

    # The conversation this fold reads: her home, or the room it was given.
    def home
      @room || @life.home
    end

    def realm
      home.taint_realm
    end

    def entity
      @life.entity
    end

    def about
      @about ||= @config["about"].present? ? Memory.entity(@config["about"]) : entity
    end

    def resting?
      Rails.cache.exist?(rest_key)
    end

    def rest_key
      room? ? "persona-fold-rest/#{@persona.key}/#{@room.id}" : "persona-fold-rest/#{@persona.key}"
    end

    # The last fold's bookmark: the newest where-things-stand a fold wrote
    # for this conversation, superseded or not.
    def bookmark
      Observation.where(conversation_id: home.id, author_entity_id: entity.id, kind: STAND)
                 .where("source->>'via' = ?", VIA).order(created_at: :desc, id: :desc).first
    end

    def spoken
      home.branch.timeline.select { |n| %w[user assistant].include?(n.role) && n.kind == "text" && n.content.present? }
    end

    # What was said after the bookmark. A bookmark whose node has left the
    # branch (a regenerated reply) falls back to its time.
    def unfolded
      nodes = spoken
      mark = bookmark or return nodes

      at = nodes.index { |n| n.content_hash == mark.node_hash }
      at ? nodes.drop(at + 1) : nodes.select { |n| n.created_at > mark.observed_at }
    end

    def size(nodes)
      nodes.sum { |n| [ n.content.length, LINE_MAX ].min }
    end

    # All but the newest LIVE characters.
    def leaving(nodes)
      live = 0
      keep_from = nodes.size
      nodes.each_with_index.reverse_each do |node, index|
        live += [ node.content.length, LINE_MAX ].min
        break if live > LIVE

        keep_from = index
      end
      nodes.first(keep_from)
    end

    def chunk(nodes)
      taken = []
      spent = 0
      nodes.each do |node|
        spent += [ node.content.length, LINE_MAX ].min
        break if spent > CHUNK && taken.any?

        taken << node
      end
      taken
    end

    # -> { "kept" => [..], "where_things_stand" => ".." }, or nil.
    def ask(nodes, guidance: nil)
      result = Completion.new(
        role: @life.config["role"].presence || @persona.model_role || ChatTurn::DEFAULT_ROLE,
        messages: [ { "role" => "user", "content" => page(nodes, guidance: guidance) } ],
        system: @config["instruction"], persona: @persona, realm: realm, operation: "fold",
        ref: "persona/#{@persona.key}/fold", schema: SCHEMA, memory: false
      ).call
      parsed = result.response&.parsed
      parsed.is_a?(Hash) && parsed["kept"].is_a?(Array) ? parsed : nil
    rescue Gateway::Refused, Gateway::Invalid => e
      Rails.logger.warn("fold #{@persona.key}: #{e.class}: #{e.message}")
      nil
    end

    def page(nodes, guidance: nil)
      parts = []
      held = already
      parts << "ALREADY IN YOUR MEMORY (do not keep these again):\n#{held.map { |o| "- #{o.body.squish.truncate(300)}" }.join("\n")}" if held.any?
      stood = standing
      parts << "WHERE THINGS STOOD (you will replace this):\n#{stood.body}" if stood
      parts << where if room?
      parts << "THE STRETCH LEAVING LIVING PRESENCE (oldest first):\n#{nodes.map { |n| line(n) }.join("\n\n")}"
      parts << "A NOTE ON THIS STRETCH (for this fold only):\n#{guidance.to_s.strip}" if guidance.present?
      parts << "Fold it: the memories worth keeping, and where things stand now."
      parts.join("\n\n")
    end

    # A memory comes back alone, weeks on, with no room on it.
    def where
      "WHERE THIS WAS: a room of its own, apart from your everyday talk with him: #{room_name}. What you keep of " \
        "it says so in its own words, so that later you know it happened there and not in the everyday."
    end

    def room_name
      @room.title.presence || "a room with no name yet"
    end

    def line(node)
      at = node.created_at.in_time_zone(@life.zone).strftime("%b %-d, %l:%M%P").squish.downcase
      who = if node.role == "user" then "him"
      elsif (guest = guest_name(node)) then guest
      elsif node.meta["whisper"] then "you (a whisper, unprompted)"
      else "you"
      end
      shown = node.attachments.present? ? " (with a picture)" : ""
      "[#{at}] #{who}#{shown}: #{node.content.squish.truncate(LINE_MAX)}"
    end

    # Her own recent notes at this realm about whom the fold is about: what
    # she already remembered herself, and what earlier folds kept.
    def already
      Observation.current.where(author_entity_id: entity.id, entity_id: about.id, realm: realm)
                 .where.not(kind: LIFE_KINDS + [ STAND ]).order(observed_at: :desc).limit(ALREADY_SHOWN).to_a.reverse
    end

    # Where things stand is kept per place: a room's is its own, and her
    # home's is the newest that no room wrote.
    def standing
      stands = Observation.current.where(author_entity_id: entity.id, entity_id: about.id, realm: realm, kind: STAND)
      stands = room? ? stands.where("source->>'room' = ?", @room.id) : stands.where("source->>'room' IS NULL")
      stands.order(observed_at: :desc).first
    end

    def keep!(nodes, answer)
      through = nodes.last
      prior = standing
      Observation.transaction do
        kept = Array(answer["kept"]).map { |m| m.to_s.strip }.compact_blank.first(KEPT_MAX).map do |memory|
          write(memory.truncate(MEMORY_MAX), kind: KEPT, through: through)
        end
        text = answer["where_things_stand"].to_s.strip.truncate(STAND_MAX).presence
        # Written every fold, even unchanged: it is the bookmark.
        stand = write(text || prior&.body || "Nothing left open.", kind: STAND, through: through)
        if prior
          stand.update_columns(supersedes_id: prior.id)
          prior.update!(superseded_by_id: stand.id, retire_reason: "a later fold")
        end
        Rails.logger.info("fold #{@persona.key}: #{nodes.size} lines through #{through.content_hash[0, 8]}, kept #{kept.size}")
        Result.new(kept: kept, stand: stand, through: through, nodes: nodes.size)
      end
    end

    # Writes a folded stretch of a room to the log, word for word. After the
    # fold is kept and never in its way: a log that cannot be written (no
    # such collection, one kept below the room) is said in the log and the
    # fold stands.
    def log!(nodes)
      name = @config["log"].presence
      return 0 unless name && room?

      collection = Records.collection!(name)
      if Realm.rank_of(collection.realm) < Realm.rank_of(realm)
        Rails.logger.warn("fold #{@persona.key}: #{name} is kept below #{room_name}; its words were not logged")
        return 0
      end

      writer = Records::Writer.new(principal: collection.principal, surface: VIA)
      records = passages(nodes).each { |record| record["data"][collection.key_path] = record.delete("key") }
      records.each_slice(Records::BATCH_LIMIT).sum do |slice|
        Records.put_many({ "collection" => collection.name, "records" => slice }, by: writer)["changed"]
      end
    rescue Records::Error => e
      Rails.logger.warn("fold #{@persona.key}: #{room_name} was not logged: #{e.message}")
      0
    end

    def passage(nodes)
      first, last = nodes.first, nodes.last
      day = first.created_at.in_time_zone(@life.zone).strftime("%b %-d, %Y")
      { "key" => Digest::SHA256.hexdigest("#{@room.id}\n#{first.content_hash}"),
        "data" => { "kind" => "room", "room" => room_name, "started_at" => first.created_at.utc.iso8601,
                    "ended_at" => last.created_at.utc.iso8601,
                    "text" => "#{room_name} (one of your rooms with him), #{day}:\n#{nodes.map { |node| said(node) }.join("\n")}" },
        "observed_at" => first.created_at.utc.iso8601,
        "source" => { "via" => VIA, "conversation" => @room.id, "node" => last.content_hash }.to_json }
    end

    # A line as it was said, whole: the log is for quoting.
    def said(node)
      at = node.created_at.in_time_zone(@life.zone).strftime("%b %-d, %Y %-l:%M%P")
      "#{node.role == 'user' ? 'him' : guest_name(node) || 'you'} (#{at}): #{node.content.strip}"
    end

    # A line in her room that another persona said (a surface may give a
    # guest a turn there under its own persona; the node keeps it as its
    # speaker): the guest's name, so that their words are never folded into
    # her memory as hers. nil for her own lines.
    def guest_name(node)
      key = node.speaker.presence
      return nil if key.nil? || key == @persona.key

      @guest_names ||= {}
      @guest_names[key] ||= Persona.find_by(key: key)&.name.presence || key
    end

    def write(body, kind:, through:)
      Memory.remember!(about: about, body: body, kind: kind, author: entity, realm: realm, observed_at: through.created_at,
                       conversation: home, node: through.content_hash, source: source)
    end

    def source
      room? ? { "via" => VIA, "room" => @room.id, "title" => @room.title }.compact : { "via" => VIA }
    end
  end
end
