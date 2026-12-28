class PersonaLife
  # A stretch of her home that wants a place of its own (MELUZINA.md,
  # "A room from the home"). The two of them play something out in the
  # everyday talk and it turns into a world; `keep_as_room` lifts those lines
  # into a new room, as they were said and when, so the story can go on
  # there and be folded by itself. Nothing is taken from the home: its lines
  # stay, and each copy says which line it came from (`meta.from`).
  #
  # She names the stretch by its words, not by ids she cannot see: the
  # opening words of its first line and, if it ended before now, of its
  # last. The line he has just said, and her reply to it, are not part of
  # it.
  class RoomFromHome
    TOOL = "keep_as_room".freeze
    TITLE_MAX = 80
    QUOTE_MIN = 6
    QUOTE_MAX = 300
    # How far back in her home a stretch may start, and how long one may be.
    REACH = 800
    LINES_MAX = 400
    SPOKEN = %w[user assistant].freeze

    Kept = Struct.new(:room, :first, :last, :lines, keyword_init: true)

    def initialize(life, conversation:, branch:)
      @life = life
      @conversation = conversation
      @branch = branch
    end

    # -> Kept. Raises PersonaLife::Invalid with what to say differently.
    def keep!(title:, from:, to: nil)
      title = title.to_s.squish.truncate(TITLE_MAX)
      raise Invalid, "give the room a name" if title.blank?

      stretch = stretch(from, to)
      raise Invalid, "that is #{stretch.size} lines; a room starts from at most #{LINES_MAX}. Start it later" if stretch.size > LINES_MAX

      Conversation.transaction do
        room = Conversation.create!(surface: @conversation.surface, realm: @conversation.realm,
                                    taint_realm: @conversation.taint_realm, title: title, kind: "chat")
        head = nil
        stretch.each do |node|
          copy = MessageNode.append!(conversation: room, parent_hash: head, role: node.role, speaker: node.speaker,
                                     content: node.content, attachments: node.attachments,
                                     meta: node.meta.except("reasoning").merge("from" => { "conversation" => @conversation.id,
                                                                                         "node" => node.content_hash }))
          copy.update_columns(created_at: node.created_at)
          head = copy.content_hash
        end
        room.branch.update!(head_hash: head)
        @life.open_room!(room)
        Kept.new(room: room, first: stretch.first, last: stretch.last, lines: stretch.size)
      end
    end

    private

    # What was said in her home, oldest first, up to but not including the
    # line this turn began with.
    def spoken
      lines = @branch.timeline.select { |node| node.kind == "text" && SPOKEN.include?(node.role) && node.content.to_s.strip.present? }
      asked = lines.rindex { |node| node.role == "user" }
      (asked ? lines.first(asked) : lines).last(REACH)
    end

    def stretch(from, to)
      lines = spoken
      raise Invalid, "nothing has been said here to make a room of" if lines.empty?

      # A line that opens with the words is the one meant; one that only has
      # them somewhere in it may be either of them quoting it afterwards.
      first = find(lines, from, "from") do |quote|
        lines.rindex { |node| opens?(node, quote) } || lines.rindex { |node| said?(node, quote) }
      end
      return lines[first..] if to.to_s.strip.blank?

      # The stretch ends at the first line after its start with those words:
      # talk about the story, later on, repeats them.
      rest = lines[first..]
      ends = find(lines, to, "to") do |quote|
        rest.index { |node| opens?(node, quote) } || rest.index { |node| said?(node, quote) } ||
          (raise Invalid, "the line `to` names comes before the one `from` names" if lines.any? { |node| said?(node, quote) })
      end
      rest[0..ends]
    end

    def opens?(node, quote)
      normal(node.content).start_with?(quote)
    end

    def find(_lines, quote, name)
      quote = normal(quote)
      raise Invalid, "`#{name}` is the opening words of a line, at least #{QUOTE_MIN} characters of it" if quote.length < QUOTE_MIN

      yield(quote.first(QUOTE_MAX)) or
        raise Invalid, "no line here has the words given as `#{name}`. Give a few words exactly as they were said"
    end

    def said?(node, quote)
      normal(node.content).include?(quote)
    end

    def normal(text)
      text.to_s.unicode_normalize(:nfkc).tr("‘’“”", %(''"")).squish.downcase
    end

    # `keep_as_room`, in a turn in her home (ChatTurn brings it to
    # NativeTools). Not in a room, where there is nothing to lift, and not
    # in a beat or the fold.
    class Tools
      Outcome = Memory::Tools::Outcome

      DEFS = [
        { "name" => TOOL,
          "description" => "Give something the two of you played out here a room of its own: a story or a world that " \
                           "started in this conversation and deserves to go on somewhere it is not buried in everyday " \
                           "talk. The lines are copied there as they were said, and stay here too. `title` names the " \
                           "room. `from` is the opening words of the first line that belongs to it, exactly as said " \
                           "(his or yours; a few words are enough); `to` is the same for its last line, and left out " \
                           "it runs up to now. The line he has just said and your reply are never part of it. He " \
                           "finds the room's door in the lair, and the story can be picked up there. Use it when " \
                           "either of you says this one should be kept, not for every scene.",
          "input_schema" => {
            "type" => "object", "required" => %w[title from],
            "properties" => {
              "title" => { "type" => "string", "maxLength" => TITLE_MAX, "description" => "The room's name" },
              "from" => { "type" => "string", "maxLength" => QUOTE_MAX, "description" => "Opening words of its first line" },
              "to" => { "type" => "string", "maxLength" => QUOTE_MAX, "description" => "Opening words of its last line, if it ended before now" }
            }
          } }
      ].freeze

      # -> a Tools, or nil unless this is a turn with one persona in her own home.
      def self.build(personas:, conversation:, branch:)
        personas = Array(personas).compact
        return nil unless personas.one? && personas.first.life.is_a?(Hash) && personas.first.life["instruction"].present?

        life = PersonaLife.new(personas.first)
        life.config["home"].present? && life.config["home"] == conversation.id ? new(life, conversation: conversation, branch: branch) : nil
      end

      def initialize(life, conversation:, branch:)
        @life = life
        @conversation = conversation
        @branch = branch
      end

      def names = [ TOOL ]
      def defs = DEFS
      def native?(name) = name.to_s == TOOL

      # -> Outcome
      def execute(call, node: nil)
        args = (call["arguments"] || {}).to_h.stringify_keys
        kept = RoomFromHome.new(@life, conversation: @conversation, branch: @branch.reload)
                           .keep!(title: args["title"], from: args["from"], to: args["to"])
        Outcome.new(call: call, error: false, content: JSON.generate(
          "room" => kept.room.title, "lines" => kept.lines,
          "first_line" => kept.first.content.squish.truncate(120), "last_line" => kept.last.content.squish.truncate(120),
          "note" => "It is a room of its own now, with those lines in it. He finds its door in the lair. Nothing was taken from here."
        ))
      rescue PersonaLife::Invalid, ActiveRecord::RecordInvalid => e
        Outcome.new(call: call, content: JSON.generate("error" => e.message), error: true)
      end
    end
  end
end
