# One rule: what happens when an agent asks for a capability.
#
#   effect   allow    approve and execute
#            deny     refuse, recorded
#            review   an LLM reviewer judges it (guidance tells it how)
#            confirm  a person must approve
#
# principal NULL applies to every agent; `capability` is an exact name or a
# glob. The most specific matching rule wins (SentinelPolicy.resolve).
#
# The rule for the pseudo-capability `sentinel.petition` is the charter for
# capability requests (Sentinel::Steward): its effect says how far the
# steward may go on its own, its guidance is the steward's brief, and
# `limits.per_day` / `limits.builds_per_day` cap petitions and forge builds.
#
# `release` (SENTINEL.md, "Releases") lets the agent put something where a
# realm below the one it asks from will see it, once it has been read:
# { down_to, default?, effect: review | confirm, guidance? }. Only a person
# sets it (set_release!), and only on a rule that names its agent.
class SentinelPolicy < ApplicationRecord
  EFFECTS = %w[allow deny review confirm].freeze
  CONSTRAINT_KEYS = %w[in max pattern].freeze
  LIMIT_KEYS = %w[per_hour per_day cost_per_day builds_per_day].freeze

  belongs_to :principal, optional: true
  has_many :guidance_changes, dependent: :restrict_with_exception

  validates :capability, presence: true
  validates :effect, inclusion: { in: EFFECTS }
  validates :capability, uniqueness: { scope: :principal_id }
  validate :principal_is_agent
  validate :constraints_shape
  validate :limits_shape
  validate :person_confirms_what_requires_one
  validate :release_shape

  before_validation { self.release = release.to_h.deep_stringify_keys.compact_blank if release.respond_to?(:to_h) }

  # The rule for (agent, capability name), or nil when nothing matches.
  # Specificity: this agent beats every agent; an exact name beats a glob
  # beats "*". `rules` lets a caller resolving many names load them once.
  def self.resolve(principal:, capability:, rules: where(principal_id: [ principal.id, nil ]).to_a)
    rules
      .select { |rule| rule.matches?(capability) }
      .max_by { |rule| [ rule.principal_id ? 1 : 0, rule.specificity ] }
  end

  def matches?(name)
    capability == "*" || capability == name || File.fnmatch?(capability, name, File::FNM_EXTGLOB)
  end

  def specificity
    return 0 if capability == "*"
    return 2 unless capability.match?(/[*?\[{]/)

    1
  end

  def for_every_agent?
    principal_id.nil?
  end

  # Change guidance on an already-held grant, and log it (GuidanceChange):
  # who approved it, when, the old and new text, and whether a petition
  # approval or an admin edit drove it. `effect` is never touched here — a
  # scope-widening or -narrowing guidance change must not loosen or tighten
  # what the grant allows. A no-op (the text is unchanged) writes nothing.
  def update_guidance!(new_guidance, **audit)
    update_scope!(guidance: new_guidance, **audit)
  end

  # Change what an already-held grant reaches — its guidance, its argument
  # constraints, or both — and log it as one GuidanceChange. A constraint
  # rewrite is the change that actually widens access (a collection pattern
  # that now admits fsa-claims), so it is on the record like the words are.
  # Pass KEEP (the default) to leave either alone. `effect` moves only when a
  # person passes one (the admin page): a petition never loosens or tightens
  # it, and Steward never passes it.
  KEEP = Object.new.freeze

  def update_scope!(guidance: KEEP, constraints: KEEP, effect: KEEP, source:, decided_by:, decider: nil, petition: nil, rationale: nil)
    raise ArgumentError, "only a person changes a grant's effect" unless effect.equal?(KEEP) || (decided_by == "human" && decider&.trusted?)

    new_effect = effect.equal?(KEEP) ? self.effect : effect.to_s
    effect_changed = new_effect != self.effect
    new_guidance = guidance.equal?(KEEP) ? self.guidance : guidance.to_s.presence
    new_constraints = constraints.equal?(KEEP) ? self.constraints : (constraints || {}).to_h.deep_stringify_keys
    guidance_changed = new_guidance != self.guidance
    constraints_changed = new_constraints != (self.constraints || {})
    return self unless guidance_changed || constraints_changed || effect_changed

    old_guidance = self.guidance
    old_constraints = self.constraints || {}
    old_effect = self.effect
    transaction do
      update!(guidance: new_guidance, constraints: new_constraints, effect: new_effect)
      guidance_changes.create!(source: source, decided_by: decided_by, decider: decider, petition: petition,
                               old_guidance: old_guidance, new_guidance: new_guidance, rationale: rationale,
                               old_constraints: (old_constraints if constraints_changed),
                               new_constraints: (new_constraints if constraints_changed),
                               old_effect: (old_effect if effect_changed), new_effect: (new_effect if effect_changed))
    end
    self
  end

  def release?
    release.present?
  end

  # A person gives, changes or takes away (nil) this grant's release, and it
  # is logged with the grant's other changes. The steward never calls this:
  # how far down an agent's words may go is not a petition's to widen.
  def set_release!(new_release, decider:, rationale: nil)
    raise ArgumentError, "only a person sets a grant's release" unless decider.nil? || decider.trusted?

    new_release = (new_release || {}).to_h.deep_stringify_keys.compact_blank
    old_release = release || {}
    return self if new_release == old_release

    transaction do
      update!(release: new_release)
      guidance_changes.create!(source: "admin", decided_by: "human", decider: decider, rationale: rationale,
                               old_guidance: guidance, new_guidance: guidance, old_release: old_release, new_release: new_release)
    end
    self
  end

  # Why these arguments fall outside the rule's constraints, or nil when
  # they are within them. constraints: { arg => [allowed] | { in:, max:,
  # pattern: } }. "realm" is reserved for the calling agent's authenticated
  # realm rather than a capability argument: no capability's input_schema
  # declares a "realm" property, so a constraint keyed "realm" would
  # otherwise always read nil out of the arguments and deny every request
  # it covers, regardless of the "in" list. This is what lets a household
  # grant a household-realm, review-effect capability to a personal-realm
  # agent (e.g. hob.board.post for skipsy) without touching the capability's
  # own minimum-realm check, which only ever raises the bar, never lowers it.
  #
  # A list argument (display.show's `displays`) is judged element by
  # element: `in` and `pattern` must hold for every item, so a grant can say
  # which displays or recipients, and `max` counts the items.
  #
  # `given_only` judges only the constrained arguments that are present: for
  # a petition's example arguments, which need not be a whole call.
  def violation(arguments, realm: nil, given_only: false)
    arguments = (arguments || {}).to_h.stringify_keys
    (constraints || {}).each do |arg, spec|
      next if given_only && arg.to_s != "realm" && !arguments.key?(arg.to_s)

      spec = { "in" => spec } if spec.is_a?(Array)
      value = arg.to_s == "realm" ? realm : arguments[arg.to_s]
      list = value.is_a?(Array)
      items = list ? value : [ value ] # a missing argument is one nil item, and fails `in`

      if spec.key?("in") && !allowed?(spec["in"], value)
        outside = items.reject { |item| allowed?(spec["in"], item) }
        unless outside.empty?
          return list ? "#{arg} must each be one of #{spec['in'].join(', ')}, got #{outside.inspect}" : "#{arg} must be one of #{spec['in'].join(', ')}, got #{value.inspect}"
        end
      end
      if spec.key?("max") && !value.nil? && measure(value) > spec["max"]
        return "#{arg} exceeds #{spec['max']}"
      end
      if spec.key?("pattern")
        unmatched = items.reject { |item| item.to_s.match?(Regexp.new(spec["pattern"])) }
        unless unmatched.empty?
          return list ? "#{arg} must each match #{spec['pattern']}, got #{unmatched.inspect}" : "#{arg} does not match #{spec['pattern']}, got #{value.inspect}"
        end
      end
    end
    nil
  end

  # The constraints in words, for whoever has to live within them or decide
  # whether to widen them: "approved matching ^(false)?$; document at most
  # 40". nil when the rule has none.
  def bounds
    parts = (constraints || {}).map do |arg, spec|
      spec = { "in" => spec } if spec.is_a?(Array)
      said = []
      said << "one of #{spec['in'].join(', ')}" if spec.key?("in")
      said << "at most #{spec['max']}" if spec.key?("max")
      said << "matching #{spec['pattern']}" if spec.key?("pattern")
      "#{arg} #{said.join(', ')}"
    end
    parts.join("; ").presence
  end

  private

  def allowed?(list, value)
    list.any? { |allowed| allowed == value || allowed.to_s == value.to_s }
  end

  def measure(value)
    case value
    when Numeric then value
    when String, Array, Hash then value.size
    else 0
    end
  end

  def principal_is_agent
    errors.add(:principal, "must be an agent") if principal && !principal.agent?
  end

  # A rule naming a person-confirmed capability exactly may confirm or deny
  # it, nothing else. A glob may say allow; the gate still asks a person.
  def person_confirms_what_requires_one
    return unless %w[allow review].include?(effect) && specificity == 2

    if Capability.find_by(name: capability)&.requires_person?
      errors.add(:effect, "must be confirm or deny: only a person may approve #{capability}")
    end
  end

  def release_shape
    return if release.blank?

    Sentinel::Release.problems(release).each { |problem| errors.add(:release, problem) }
    errors.add(:release, "is given to one agent by name, not to every agent") if principal_id.nil?
  end

  def constraints_shape
    return if constraints.blank?
    return errors.add(:constraints, "must be an object of argument => rule") unless constraints.is_a?(Hash)

    constraints.each do |arg, rule|
      rule = { "in" => rule } if rule.is_a?(Array)
      next errors.add(:constraints, "#{arg}: rule must be an array or object") unless rule.is_a?(Hash)

      unknown = rule.keys - CONSTRAINT_KEYS
      errors.add(:constraints, "#{arg}: unknown keys #{unknown.join(', ')}") if unknown.any?
      Regexp.new(rule["pattern"]) if rule["pattern"]
    end
  rescue RegexpError => e
    errors.add(:constraints, "bad pattern: #{e.message}")
  end

  def limits_shape
    return if limits.blank?
    return errors.add(:limits, "must be an object") unless limits.is_a?(Hash)

    unknown = limits.keys - LIMIT_KEYS
    errors.add(:limits, "unknown keys #{unknown.join(', ')}") if unknown.any?
    limits.each { |k, v| errors.add(:limits, "#{k} must be a positive number") unless v.is_a?(Numeric) && v.positive? }
  end
end
