# A slip: a dose a persona did not take (MEMORY.md, "A slip"). A person gives
# it; she is never told. Where a dose of her own bends what she recalls and
# how hard she is held to a thought, a slip changes who her sheet says she
# is, for a while, and only some of the time.
#
# It is a revision of her sheet (PersonaSheet) that is never applied: ops in
# the sheet's own vocabulary (add, set, replace, remove), laid over the
# sheet as it stands whenever the altered her is the one writing. Her
# constitution (`prompt.system_core`) cannot be reached from the sheet, so it
# cannot be reached from here either.
#
# It may also carry a `voice`: how the altered her talks, in her own words.
# A sheet says who she is. How she sounds is said by her card, and shown by
# every line of hers already in the conversation, and a changed sheet alone
# loses to both. So a voice stands in for the card's own account of how she
# talks (its VOICE block, when the card has one) and is said again as the
# last thing in her system text (`card`, `said_last`). Nothing else of her
# card can be reached.
#
# The altered her may be written by another model. A page changes what she
# reads; the model that has been her all week still sounds like the thread
# in front of it. So when hob has a model role named after hers that ends in
# `-slipped` (`meluzina-slipped`), the calls the altered her writes are asked
# of it, under the same prompt, and a call it will not answer is asked of
# her own (`Slip.writer`, ChatTurn). Which model that is stays a role's
# business (README: a model is a role, never code); with no such role she
# is written by her own, as before.
#
# Who is writing is drawn, not fixed. `hold` is the chance that it is the
# altered her: the level's peak times the curve a dose rides (Dose::Curve).
# It is drawn again at every seam of a turn (Slip::Mind): the start, each
# round of a tool loop, and, when the slip flickers, a sentence or three into
# a reply, where hob hangs up on the model and asks the other her to go on.
# So a sober her reads back words she did not choose, in her own voice, with
# nothing to say why. Nothing tells her; `note` does not exist here.
#
# It is in force only with the person who gave it (`with`, a Counterpart
# ref), and only in a conversation kept at or above its realm: a beat of her
# life has nobody on the other end, so her diary, her whispers and her
# dreams are written sober.
#
# One at a time, kept on the persona (`personas.slip`), beside the ones that
# have ended (`past`) and the ones written down to give again (`shelf`,
# Slip::Shelf; a slip given from there carries its recipe's `name`). What the altered her wrote is tagged on its node
# (`meta.slip`: the slip's id, and which characters were hers) and never
# taken back: it stays in the conversation, and she may remember it.
class Slip
  LEVELS = { "low" => 0.3, "medium" => 0.6, "high" => 0.9 }.freeze
  MINUTES = Dose::MINUTES
  DEFAULT_MINUTES = Dose::DEFAULT_MINUTES
  # How many ended ones the persona keeps, newest last.
  PAST = 20
  VOICE_LIMIT = 1_200
  # What heads a slip's voice where it ends her system text.
  VOICE_FRAME = "## How you talk\n\n(In your own words. Every line you write sounds like this.)".freeze
  # A card's own account of how she talks opens on a line that starts with
  # VOICE, and runs to the next block that opens on a heading.
  VOICE_HEAD = /\AVOICE\b/
  CARD_HEADING = /\A(?:#|[A-Z][A-Z' ]{2,}(?: —|:| -))/
  # What ends the name of the model role that writes for the altered her:
  # her own role's name, then this.
  WRITER = "-slipped".freeze
  # The tag on a node (MessageNode#meta) the altered her wrote.
  TAG = "slip".freeze
  # The stop reason of a reply hob hung up on (Gateway::Transport).
  CUT = "cut".freeze
  # Said to whichever her goes on after a cut, after what was written so
  # far. Never a node and never in a snapshot, like ChatTurn::EMPTY_NUDGE.
  GO_ON = "(hob: your message was cut off while it was sending. What you had written is above. Carry on from " \
          "exactly where it stops: don't repeat it, and don't mention the cut.)".freeze

  attr_reader :id, :level, :given_at, :minutes, :ops, :realm, :with, :flicker, :name, :voice

  # -> the role that writes for the altered her of a persona whose own role
  # is `role`, or nil when hob has none.
  def self.writer(role)
    slug = "#{role}#{WRITER}"
    slug if role.present? && ModelRole.exists?(role: slug)
  end

  # -> the model that role starts with: for the person who gives slips to
  # see who the altered her is written by. nil when it is her own.
  def self.writer_model(persona)
    role = writer(persona&.model_role.presence || ChatTurn::DEFAULT_ROLE) or return nil
    ModelRole.find_role!(role).chain.first.to_h["model"]
  end

  # -> the slip she is under now, or nil.
  def self.of(persona, now: Time.current)
    kept = persona&.slip.to_h["current"]
    return nil if kept.blank?

    slip = new(**kept.symbolize_keys.slice(:id, :level, :minutes, :ops, :realm, :with, :flicker, :name, :voice),
               given_at: Time.iso8601(kept["given_at"]))
    slip.running?(now) ? slip : nil
  rescue ArgumentError, TypeError
    nil
  end

  # by: the person giving it; it holds only with them. realm: the lowest
  # realm of conversation it shows in (default: the clearance it was given at).
  # name: the recipe it was given from (Slip::Shelf), when it was.
  # voice: how the altered her talks, in her own words (optional).
  def self.give!(persona, by:, level:, ops:, minutes: nil, realm: nil, flicker: true, name: nil, voice: nil,
                 now: Time.current)
    raise Gateway::Invalid, "a slip is a person's to give" unless by&.trusted?

    given = checked(persona, level: level, minutes: minutes, realm: realm, ops: ops, voice: voice)
    file!(persona, now: now)
    slip = new(id: ULID.generate, given_at: now, with: "principal:#{by.name}", flicker: flicker != false,
               name: name.presence, **given.symbolize_keys)
    persona.update_columns(slip: persona.slip.to_h.merge("current" => slip.kept))
    slip
  rescue ArgumentError => e
    raise Gateway::Invalid, e.message
  end

  # What a slip is given with, checked against her sheet as it stands and
  # the giver's clearance. -> { "level", "minutes", "realm", "ops" }, and
  # "voice" when it has one.
  def self.checked(persona, level:, ops:, minutes: nil, realm: nil, voice: nil)
    level = level.to_s.strip.downcase
    raise Gateway::Invalid, "level is #{LEVELS.keys.join(', ')}" unless LEVELS.key?(level)

    minutes = (minutes.presence || DEFAULT_MINUTES).to_i
    raise Gateway::Invalid, "minutes is #{MINUTES.min} to #{MINUTES.max}" unless MINUTES.cover?(minutes)

    realm = realm.presence || Clearance.current
    if Realm.rank_of(realm) > Realm.rank_of(Clearance.current)
      raise Gateway::Invalid, "a slip is given at or below the giver's clearance"
    end

    ops = PersonaSheet.validate_ops!(ops).map { |op| op.to_h.stringify_keys.slice("op", "section", "entry", "text") }
    PersonaSheet.new(persona).check!(ops, realm: realm)
    voice = voice.to_s.strip.presence
    raise Gateway::Invalid, "voice is up to #{VOICE_LIMIT} characters" if voice && voice.length > VOICE_LIMIT

    { "level" => level, "minutes" => minutes, "realm" => realm, "ops" => ops, "voice" => voice }.compact
  end

  # -> the slip that was running, or nil.
  def self.end!(persona, now: Time.current)
    running = of(persona, now: now)
    file!(persona, now: now)
    running
  end

  # Moves whatever is kept as current into `past`, with when it ended.
  def self.file!(persona, now: Time.current)
    kept = persona.slip.to_h
    current = kept["current"]
    return if current.blank?

    ran_out = Time.iso8601(current["given_at"]) + current["minutes"].to_i.minutes
    ended = current.merge("ended_at" => [ now, ran_out ].min.utc.iso8601)
    persona.update_columns(slip: kept.except("current").merge("past" => (Array(kept["past"]) + [ ended ]).last(PAST)))
  end
  private_class_method :file!

  def initialize(id:, level:, given_at:, minutes:, ops:, realm:, with:, flicker: true, name: nil, voice: nil)
    @id = id.to_s
    @level = level.to_s
    @given_at = given_at
    @minutes = minutes.to_i
    @ops = Array(ops).map { |op| op.to_h.stringify_keys }
    @realm = realm.to_s
    @with = with.to_s
    @flicker = flicker != false
    @name = name.presence&.to_s
    @voice = voice.to_s.strip.presence
    raise ArgumentError, "no such level" unless LEVELS.key?(@level) && @minutes.positive?
    raise ArgumentError, "a slip changes something" if @ops.empty?
  end

  def ends_at
    given_at + minutes.minutes
  end

  def running?(now = Time.current)
    now >= given_at && now < ends_at
  end

  # The chance, right now, that the altered her is the one writing.
  def hold(now = Time.current)
    return 0.0 unless running?(now)

    (LEVELS.fetch(level) * Dose::Curve.at((now - given_at) / (ends_at - given_at))).round(2)
  end

  # Whether it reaches this turn at all: the one who gave it is the one
  # there, and the conversation is kept at or above the slip's realm.
  def reaches?(counterpart:, realm:)
    counterpart&.ref == with && Realm.rank_of(realm) >= Realm.rank_of(self.realm)
  end

  # Her sheet's sections with the slip laid over them.
  def over(sheet, sections)
    sheet.overlay(sections, Layer.new("slip", ops, realm, 0))
  end

  # Her card as the altered her reads it: the slip's voice in place of the
  # card's own account of how she talks. A card that has none, and a slip
  # with no voice, leave it as it is.
  def card(core)
    return core if voice.nil?

    blocks = core.to_s.split(/\n{2,}/)
    at = blocks.index { |block| block.match?(VOICE_HEAD) } or return core
    rest = blocks[(at + 1)..].drop_while { |block| !block.match?(CARD_HEADING) }
    [ *blocks[0...at], blocks[at].lines.first.chomp, voice, *rest ].join("\n\n")
  end

  # Her voice where it ends the system text: the last thing the altered her
  # reads about herself before she speaks.
  def said_last
    voice && "#{VOICE_FRAME}\n\n#{voice}"
  end

  # What the persona keeps (`personas.slip.current`).
  def kept
    { "id" => id, "level" => level, "given_at" => given_at.utc.iso8601, "minutes" => minutes, "ops" => ops,
      "realm" => realm, "with" => with, "flicker" => flicker, "name" => name, "voice" => voice }.compact
  end

  # For the person who gave it. sheet: hers with the slip over it, at the
  # reader's clearance, for a door that builds its own prompt (kat).
  def as_json(persona: nil, now: Time.current)
    json = kept.merge("ends_at" => ends_at.utc.iso8601, "hold" => hold(now))
    return json unless persona

    sheet = PersonaSheet.new(persona)
    json.merge("sheet" => { "sections" => over(sheet, sheet.state).reject { |_, entries| entries.empty? }
                                                                    .transform_values { |es| es.map { |e| { "id" => e.id, "text" => e.text } } } })
  end

  # What PersonaSheet#overlay replays: a revision in shape, never one in the table.
  Layer = Struct.new(:id, :ops, :realm, :version)

  # Which her is writing, through one turn. Drawn at the start, drawn again
  # at each round of a tool loop (`round!`), and offered a cut a sentence or
  # three into each reply (`cut`): there the next writer is drawn, and only
  # a draw that comes out the other way is a seam. hob then hangs up, and
  # the other her goes on from what is written.
  class Mind
    # Cuts in one turn, however long it runs.
    SEAMS = 2
    # How far into a stretch of text a seam may fall, in sentences.
    SENTENCES = (1..3)
    # Where a sentence or a line ends and the next one has begun.
    BOUNDARY = /(?:[.!?…]["'”’)\]*_~]*\s+|\n\s*)(?=\S)/

    attr_reader :slip

    class << self
      # Where the draws come from. Tests script them here.
      attr_writer :rng

      def rng
        @rng || Random.new
      end
    end

    # -> a Mind, or nil when no slip reaches this turn.
    def self.for(personas:, counterpart:, conversation:, now: Time.current, rng: self.rng)
      personas = Array(personas).compact
      return nil unless personas.one?

      slip = Slip.of(personas.first, now: now) or return nil
      realm = [ Clearance.current, conversation.realm ].compact.min_by { |r| Realm.rank_of(r) }
      slip.reaches?(counterpart: counterpart, realm: realm) ? new(slip, now: now, rng: rng) : nil
    end

    def initialize(slip, now: Time.current, rng: Random.new)
      @slip = slip
      @hold = slip.hold(now)
      @rng = rng
      @seams = slip.flicker ? SEAMS : 0
      @altered = false
    end

    def altered?
      @altered
    end

    # The slip, when the altered her is writing: what the pipeline lays over her sheet.
    def over
      @altered ? @slip : nil
    end

    # A new round of the turn: whose it is, and where its first seam may fall.
    def round!
      @altered = draw
      arm(0)
      self
    end

    # text: everything this call has said so far. -> the index to cut it at
    # (the next writer is then the other her), or nil to let it run.
    def cut(text)
      return nil unless @seams.positive? && @target

      at = boundary(text) or return nil
      if draw == @altered
        arm(at)
        return nil
      end

      @seams -= 1
      @altered = !@altered
      arm(0)
      at
    end

    private

    def draw
      @rng.rand < @hold
    end

    def arm(from)
      @from = from
      @target = @rng.rand(SENTENCES)
    end

    # The end of the @target-th sentence after @from, once the next has begun.
    # A sentence has a word in it: a reply that opens on a blank line or an
    # ellipsis has not said one yet, and a cut there would keep nothing.
    def boundary(text)
      at = @from
      @target.times do
        loop do
          found = BOUNDARY.match(text, at) or return nil
          said = text[at...found.begin(0)]
          at = found.end(0)
          break if said.match?(/[[:alnum:]]/)
        end
      end
      at
    end
  end

  # The tag for a node the altered her wrote all or part of, or nil.
  # parts: [[text, altered?], ...] in the order they were written.
  def self.tag(slip, parts)
    return nil unless slip && parts.any? { |_, altered| altered }

    at = 0
    spans = parts.filter_map do |text, altered|
      from = at
      at += text.length
      [ from, at ] if altered && at > from
    end
    { TAG => { "id" => slip.id, "altered" => spans } }
  end
end
