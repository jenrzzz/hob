module Sentinel
  # Releases (SENTINEL.md, "Releases"): an agent asking from a higher realm
  # puts something where a lower one will see it. Nothing else in hob lets
  # words go down: a handler refuses a sink below the request's clearance,
  # because the agent may have read anything up to where it asks from. A
  # grant with a `release` opens that, one request at a time:
  #
  #   - the handler says where the request would land (Native::Base.sink);
  #   - when that is below where it was asked from, and no lower than the
  #     grant's `down_to`, everything the request carries is read first, by
  #     the release reviewer or by a person (the grant's `effect`);
  #   - released, the request runs at the sink's realm, not the agent's, so
  #     the arguments that were read are the only thing that went down.
  #
  # No release on the grant, or a sink below its floor, and nothing here
  # applies: the handler refuses as it always has.
  module Release
    EFFECTS = %w[review confirm].freeze
    KEYS = %w[down_to default effect guidance].freeze

    # Where a request would land. `realm` nil is a thing with no place of its
    # own yet (a board nobody has put in a rotation): the grant's `default`
    # is where it goes. `unread` names what the reviewer cannot read (a
    # picture), which sends the request to a person.
    # `note` is what the reader should know about something the request
    # names without carrying (a board already kept where it is going).
    Sink = Struct.new(:realm, :label, :audience, :unread, :note, keyword_init: true)

    Plan = Struct.new(:from, :to, :sink, :effect, :guidance, keyword_init: true) do
      def record
        { "from" => from, "to" => to, "sink" => sink.label, "effect" => effect }
      end

      def crossing
        "from #{from} to #{to} (#{sink.label})"
      end
    end

    module_function

    # What is wrong with a grant's release; [] when it reads.
    def problems(release)
      return [] if release.blank?
      return [ "must be an object" ] unless release.is_a?(Hash)

      problems = []
      unknown = release.keys - KEYS
      problems << "unknown keys #{unknown.join(', ')}" if unknown.any?
      problems << "down_to must be a realm" unless realm?(release["down_to"])
      problems << "default must be a realm" unless release["default"].nil? || realm?(release["default"])
      problems << "effect must be review or confirm" unless EFFECTS.include?(release["effect"])
      problems << "guidance must be text" unless release["guidance"].nil? || release["guidance"].is_a?(String)
      if problems.empty? && release["default"] && Realm.rank_of(release["default"]) < Realm.rank_of(release["down_to"])
        problems << "default is below down_to"
      end
      problems
    end

    # -> a Plan when this request, under this rule, would go down and may; nil
    # when it stays where it was asked from, or the grant does not reach.
    def plan(request, rule)
      grant = rule&.release.presence or return nil
      handler = request.capability.handler
      sink = handler.sink(request) if Native.lands?(handler)
      return nil if sink.nil?

      to = sink.realm || grant["default"]
      return nil unless to && reaches?(grant, from: request.realm, to: to)

      Plan.new(from: request.realm, to: to, sink: sink, effect: grant["effect"], guidance: grant["guidance"].presence)
    end

    def reaches?(grant, from:, to:)
      Realm.rank_of(to) < Realm.rank_of(from) && Realm.rank_of(to) >= Realm.rank_of(grant["down_to"])
    end

    # Whether `agent`, asking for `capability` from `from`, holds a grant
    # that could release to `to`: for a handler telling it what it can reach.
    def open?(agent:, capability:, from:, to:)
      grant = SentinelPolicy.resolve(principal: agent, capability: capability)&.release.presence
      grant.present? && reaches?(grant, from: from, to: to)
    end

    # The capabilities a rule covers whose requests land somewhere, by name:
    # where a release on it would do anything. Empty, and a release is idle.
    def lands(rule)
      Capability.enabled.where(venue: "native").order(:name)
                .select { |capability| rule.matches?(capability.name) && Native.lands?(capability.handler) }.map(&:name)
    end

    # A release as a person's form or app sends it: nil, blank or with no
    # `down_to` is none. -> the hash to keep, or nil.
    def given(value)
      value = value.to_h.deep_stringify_keys.slice(*KEYS).compact_blank if value.respond_to?(:to_h)
      value.presence && value["down_to"].present? ? value : nil
    end

    # Whether a person may still recall this request: it went down and ran.
    def recallable?(request)
      request.released? && request.status == "completed" && request.release["recalled_at"].nil?
    end

    # The grant's release in words, for the agent that holds it.
    def said(release)
      return nil if release.blank?

      how = release["effect"] == "confirm" ? "a person reads it first" : "it is read first"
      "Asked from above where it would land, this can still go down as far as #{release['down_to']}: #{how}, whole, and " \
        "it is refused if it carries anything that belongs above there. Send only what anyone there may see."
    end

    # A person says a released request should not have gone out: what it put
    # up comes down (when the handler knows how), the grant's release drops
    # to `confirm` so a person reads the next one, and the request says so.
    # Run at a clearance that can see the request.
    def recall!(request, by:, rationale: nil)
      raise Invalid, "only a person recalls a release" unless by&.trusted?
      raise Invalid, "request #{request.id} was not released" unless request.released?
      raise Invalid, "request #{request.id} was already recalled" if request.release["recalled_at"]
      raise Invalid, "request #{request.id} is #{request.status}: nothing went out to recall" unless request.status == "completed"

      handler = request.capability.handler
      taken = handler.respond_to?(:recall) ? handler.recall(request) : nil
      rule = SentinelPolicy.resolve(principal: request.principal, capability: request.capability.name)
      if rule&.release.present? && rule.release["effect"] != "confirm"
        rule.set_release!(rule.release.merge("effect" => "confirm"), decider: by,
                          rationale: "recalled request #{request.id}#{": #{rationale}" if rationale.present?}")
      end
      request.update!(release: request.release.merge("recalled_at" => Time.current.utc.iso8601, "recalled_by" => by.name,
                                                     "recalled_because" => rationale.presence, "taken_down" => taken).compact)
      request
    end

    def realm?(slug)
      slug.is_a?(String) && Realm.rank_of(slug).present?
    rescue ArgumentError
      false
    end
  end
end
