module People
  # People from a person's own address book (PEOPLE.md, "From a person's
  # contacts"): the companion app sends the cards they picked, and each makes
  # someone new, fills in someone known, or comes back to be asked about.
  #
  # A card says that its handles are one person's, and the person whose key
  # this is sent it: that is their say-so for attaching a handle, which an
  # agent needs approval for. But a card can hold a number two people share,
  # and a wrong merge leaks. So a card is taken for someone known only if they
  # hold one of its handles *and* their names agree. Otherwise it is `unsure`,
  # and is sent again with who the person says it is.
  #
  # A handle stays whose it is, always. Sending a card again changes nothing.
  module Cards
    LIMIT = 100
    ATTRIBUTES = %w[cards realm].freeze
    CARD_FIELDS = %w[name names handles key_dates person].freeze
    NEW = "new".freeze
    # What tells a parent and child of one name, and one number, apart.
    GENERATIONS = %w[jr sr ii iii iv junior senior].freeze

    module_function

    # { cards: [{ name, names?, handles, key_dates?, person? }], realm? }
    # `realm` is where new people go; those known stay where they are.
    # `person` answers an `unsure`: the id of who it is, or "new".
    # -> { results: [{ outcome, person?, reason?, people?, left_out? }] }, in order;
    # `people` are who an `unsure` one might be, each with the handles they share.
    # Each card stands alone: one that will not do is `refused`, not the rest.
    def import(attrs, by:)
      attrs = People.known!(attrs, ATTRIBUTES, "attribute")
      cards = attrs["cards"]
      raise Invalid, "cards is a list of 1 to #{LIMIT}" unless cards.is_a?(Array) && cards.size.between?(1, LIMIT)

      realm = attrs["realm"].presence || Current.clearance or raise Invalid, "realm is required"
      People.realm!(realm)
      results = cards.map do |card|
        Person.transaction(requires_new: true) { take!(card, realm: realm, by: by) }
      rescue Invalid, NotFound => e
        { "outcome" => "refused", "reason" => e.message }
      end
      { "results" => results }
    end

    def take!(card, realm:, by:)
      card = People.known!(card, CARD_FIELDS, "card field")
      name = People.name!(card["name"])
      names = People.names!(card["names"])
      dates = People.key_dates!(card["key_dates"])
      handles, left_out = readable!(card["handles"])
      raise Invalid, "no phone number or email address hob can read" if handles.empty?

      held = handles.filter_map { |h| [ h, holder(h) ] if holder(h) }.to_h
      person = who(card["person"], held.values.uniq, [ name, *names ])
      return unsure(held) if person == :unsure

      held.each { |h, owner| left_out << left(h[:address], "#{owner.display_name}'s") unless owner == person }
      handles -= held.keys
      if person
        outcome = fill!(person, name, names, dates, handles, left_out) ? "updated" : "unchanged"
      else
        raise Invalid, "all it has is already someone else's" if handles.empty?

        outcome = "created"
        person = Person.create!(display_name: name, names: (names - [ name ]).first(Person::NAMES_LIMIT), key_dates: dates, realm: realm,
                                principal: People.default_whose(by), created_by: by.principal,
                                # All of them: someone's toll-free work line does not make them a service.
                                automated: handles.all? { |h| Handles.automated?(h[:kind], h[:address]) })
        attach!(person, handles, left_out)
      end
      { "outcome" => outcome, "person" => brief(person), "left_out" => left_out.presence }.compact
    rescue ActiveRecord::RecordInvalid => e
      People.invalid!(e.record)
    end

    # The person a card is about, nil for someone new, or :unsure.
    def who(said, holders, names)
      return nil if said == NEW
      return People.person!(said) if said.present?
      return nil if holders.empty?

      agreeing = holders.select { |person| same_name?(person, names) }
      agreeing.one? ? agreeing.first : :unsure
    end

    # Someone known, given what the card has and they do not. What a person or
    # an agent has already said of them stands. -> whether anything changed
    def fill!(person, name, names, dates, handles, left_out)
      person.display_name = name if bare?(person)
      known = [ person.display_name, *person.names ].map(&:downcase)
      person.names = (person.names + [ name, *names ].reject { |n| known.include?(n.downcase) }).uniq.first(Person::NAMES_LIMIT)
      kinds = person.key_dates.pluck("kind")
      person.key_dates = (person.key_dates + dates.reject { |d| kinds.include?(d["kind"]) }).first(Person::KEY_DATES_LIMIT)
      changed = person.changed?
      person.save!
      attach!(person, handles, left_out) || changed
    end

    # -> whether any was attached
    def attach!(person, handles, left_out)
      room = [ HANDLES_LIMIT - person.handles.count, 0 ].max
      handles.drop(room).each { |h| left_out << left(h[:address], "a person has at most #{HANDLES_LIMIT} handles") }
      handles.first(room).each { |h| People.attach!(person, **h) }.any?
    end

    # The handles hob can read, normalized, and the rest with why not.
    def readable!(value)
      raise Invalid, "handles is a list of { address, kind?, label? }" unless value.is_a?(Array) && value.all? { |h| h.is_a?(Hash) }

      left_out = []
      handles = value.filter_map do |item|
        item = People.known!(item, %w[address kind label], "handle field")
        raise Invalid, "a handle's address is text" unless item["address"].is_a?(String)

        address = plain(item["address"])
        kind = item["kind"].presence || Handles.infer(address)
        if kind == "phone" && (problem = phone_problem(address))
          left_out << left(address, problem)
          next
        end
        kind, address = Handles.normalize(address, kind: kind)
        { kind: kind, address: address, label: People.label!(item["label"]&.to_s&.truncate(PersonHandle::LABEL_LIMIT)) }
      rescue Invalid => e
        raise if address.nil?

        left_out << left(address, e.message)
        nil
      end
      [ handles.uniq { |h| [ h[:kind], h[:address] ] }, left_out ]
    end

    # As typed: Contacts pads numbers with no-break spaces and direction marks.
    def plain(address)
      address.gsub(/\p{Cf}/, "").gsub(/\p{Z}/, " ").gsub(/\p{Pd}/, "-").strip
    end

    # A number that would be normalized into someone else's, or no one's.
    def phone_problem(address)
      return if address.match?(Handles::SHORT_CODE)
      return "not a number hob can read" unless address.match?(Handles::PHONE)

      "no area code" if !address.start_with?("+") && address.gsub(/\D/, "").length.between?(7, 9)
    end

    def holder(handle)
      found = PersonHandle.find_by(kind: handle[:kind], address: handle[:address])
      found && People.live(found.person)
    end

    def same_name?(person, names)
      return true if bare?(person)

      theirs = [ person.display_name, *person.names ].map { |n| words(n) }
      names.map { |n| words(n) }.any? { |mine| theirs.any? { |other| agree?(mine, other) } }
    end

    # The same words, or one is the other said shorter: "Eugene", "Eugene Fox".
    def agree?(one, other)
      return false if one.empty? || other.empty?
      return true if one == other

      one.first == other.first && ((one - other).empty? || (other - one).empty?) && one & GENERATIONS == other & GENERATIONS
    end

    # Without accents, which one address book has and another does not.
    def words(name)
      name.unicode_normalize(:nfkd).gsub(/[\u0300-\u036F]/, "").downcase.scan(/[\p{L}\p{M}\p{N}]+/)
    end

    # Made from a message before anyone's Contacts had a name for it.
    def bare?(person)
      person.handles.any? { |h| h.address == person.display_name || Handles.normalize(person.display_name) == [ h.kind, h.address ] }
    rescue Invalid
      false
    end

    # Who it might be, and by which of the card's handles.
    def unsure(held)
      people = held.group_by(&:last).map { |person, has| brief(person).merge("handles" => has.map { |h, _| h[:address] }) }
      { "outcome" => "unsure", "people" => people }
    end

    def brief(person) = { "id" => person.id, "display_name" => person.display_name }
    def left(address, reason) = { "address" => address, "reason" => reason }
  end
end
