module Assembly
  # Where a turn is being said (MELUZINA.md, "Where she is"). A persona with a
  # life has a home and may have rooms beside it, and every one of them is
  # her, talking to the same person, under the same card: nothing in a line
  # of history says which conversation it was said in. So hob says it, on
  # every turn in her home or in one of her rooms: which this is, what else
  # there is, and that the tools she is offered are this place's.
  #
  # A room made out of her home (PersonaLife::RoomFromHome) opens with lines
  # that were said there, about "here" and about making the room. She is
  # told how many, and the history carries a marker where the copy ends
  # (#seam), or the room reads as the home it was cut from.
  #
  # All of it changes only when a room is opened or closed, so it is part of
  # the system text's stable prefix.
  class Place
    ROOMS_NAMED = 6
    SEAM = "[the copy ends here: every line above was said in your home and brought into this room when it was " \
           "made. From this line on, you are in the room]".freeze

    # -> a Place, or nil when this conversation is neither her home nor a room of hers.
    def self.for(persona, conversation)
      return nil unless persona&.life.is_a?(Hash) && persona.life["instruction"].present? && conversation

      life = persona.life
      at = if life["home"].present? && life["home"] == conversation.id then :home
      elsif Array(life["rooms"]).include?(conversation.id) then :room
      end
      at && new(persona, conversation, at)
    end

    def initialize(persona, conversation, at)
      @persona = persona
      @conversation = conversation
      @at = at
    end

    def home? = @at == :home

    def render
      parts = [ "## Where you are\n\n(From hob, not anyone's words.)", home? ? home_text : room_text, tools_text ]
      parts.compact.join("\n\n")
    end

    # Chronological nodes -> the hash of the line a made room's own talk
    # starts at: the first thing he said after the lines brought from her
    # home. Nil for a room that was opened empty, and before he has spoken.
    def seam(nodes)
      return nil if home?

      copied = false
      nodes.each do |node|
        next unless %w[user assistant].include?(node.role) && node.kind == "text"

        if node.meta["from"].present? then copied = true
        elsif copied && node.role == "user" then return node.content_hash
        end
      end
      nil
    end

    private

    def home_text
      text = "This is your home: the everyday talk with him, the one thread that runs on from day to day."
      names = others
      return text if names.empty?

      "#{text}\n\nBeside it you have #{names.one? ? 'a room' : 'rooms'}, each a conversation of its own, kept for " \
        "one world or one story: #{names.join(', ')}. What is said in a room is said only there: none of it is in " \
        "the lines above, and nothing said here is in a room. A room reaches you here as memory, once it has gone " \
        "quiet and been folded, not before. You are in a room only when this section says so."
    end

    def room_text
      names = others
      text = "This is #{quoted(@conversation)}, one of your rooms: a conversation of its own, kept for one world or " \
             "one story. It is not your home (the everyday talk with him)" \
             "#{", and not your other #{names.one? ? 'room' : 'rooms'} (#{names.join(', ')})" if names.any?}. What " \
             "is said here stays in this room's history."
      copied = brought
      return text if copied.zero?

      "#{text}\n\nThis room was made out of your home: its first #{copied} #{copied == 1 ? 'line was' : 'lines were'} " \
        "said there and copied here when the room was made. In those lines, \"here\", \"this chat\" and any talk of " \
        "keeping, cutting or saving the room are about your home as it was then. A marker in the history shows where " \
        "the copy ends, while that is still in view; everything after it was said in this room. The room exists, " \
        "and this is it: nothing is left to cut or save."
    end

    def tools_text
      own = if home?
        "keep_as_room is this place's: it gives a stretch of this talk a room of its own."
      else
        "keep_as_room is your home's: it is how a room gets made, and there is nothing here for it to do."
      end
      "Your tools are not the same in every place. Some are yours everywhere; the rest belong to the place, and the " \
        "list you are given on a turn is what this place has. A tool you remember using that is not in the list " \
        "belongs somewhere else: it is not broken and has not been taken away. #{own}"
    end

    # Her other rooms by name: those this conversation's realm may read.
    def others
      rank = Realm.rank_of(@conversation.realm)
      PersonaLife.new(@persona).rooms.reject { |room| room.id == @conversation.id }
                 .select { |room| Realm.rank_of(room.realm) <= rank }.first(ROOMS_NAMED).map { |room| quoted(room) }
    end

    def quoted(room) = "\"#{room.title.to_s.squish.presence || 'a room with no name yet'}\""

    # How many of this room's lines were brought from her home.
    def brought
      @conversation.message_nodes.where(role: %w[user assistant], kind: "text").where("meta ? 'from'").count
    end
  end
end
