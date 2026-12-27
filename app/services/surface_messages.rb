# News from a surface (SENTINEL.md, "News from a surface"): a plugin
# installation tells an agent that something of its own is ready, in the
# inbox and by the wake that hob.agent.message uses (AgentMessage,
# PersonaLife::Wake). It is not the sentinel's: a surface asks for nothing
# and holds no rules. What it may do here is a person's row
# (SurfaceCorrespondent), one surface to one agent, and PER_HOUR and
# PER_DAY of them.
#
#   SurfaceMessages.deliver!(plugin: kat, to: "meluzina", body: "3 pictures landed", ref: "mirror/41")
#
# `ref` is the surface's own name for the note. The same one again is the
# same note: nothing is written and nobody is woken, so a surface may
# retry, and a captured request sent again does nothing.
class SurfaceMessages
  # Refused, and why, in words for whoever runs the surface.
  class Refused < StandardError; end
  class NotAllowed < Refused; end
  class TooMany < Refused; end

  CAPABILITY = "hob.agent.message".freeze
  PER_HOUR = 6
  PER_DAY = 20
  MAX_REF = 100

  Receipt = Struct.new(:message, :wakes, :repeat, keyword_init: true)

  def self.deliver!(...) = new(...).deliver!

  def initialize(plugin:, to:, body:, ref:)
    @plugin = plugin
    @to = to
    @body = body
    @ref = ref
  end

  # -> Receipt. Raises Refused.
  def deliver!
    ref = ref!
    body = body!
    correspondent = correspondent!
    tier = tier!(correspondent.agent)

    message, repeat = correspondent.with_lock do
      kept = ::AgentMessage.find_by(sender: @plugin.principal, recipient: correspondent.agent, ref: ref)
      next [ kept, true ] if kept

      within_limits!(correspondent.agent)
      [ ::AgentMessage.create!(sender: @plugin.principal, recipient: correspondent.agent, body: body, ref: ref), false ]
    end
    # At the tier an agent's own send would run at.
    wakes = repeat ? false : Clearance.with(tier) { PersonaLife::Wake.messaged(message) }
    Receipt.new(message: message, wakes: wakes, repeat: repeat)
  end

  private

  def ref!
    raise Refused, "ref is required: your own name for this message, 1 to #{MAX_REF} characters" unless @ref.is_a?(String) && @ref.present?
    raise Refused, "ref exceeds #{MAX_REF} characters" if @ref.length > MAX_REF

    @ref
  end

  def body!
    raise Refused, "body must be plain text" unless @body.is_a?(String) && !@body.match?(/[[:cntrl:]&&[^\n]]/)

    body = @body.strip
    raise Refused, "body is required" if body.empty?
    raise Refused, "body exceeds #{::AgentMessage::MAX_BODY} characters (#{body.length})" if body.length > ::AgentMessage::MAX_BODY

    body
  end

  # The person's row for this pair. The same answer whether or not there is
  # such an agent. A personal installation reaches no agent, as no agent
  # reaches it (Plugin#unavailable_to).
  def correspondent!
    row = SurfaceCorrespondent.joins(:agent).find_by(plugin: @plugin, principals: { name: @to.to_s })
    if row.nil?
      raise NotAllowed, "nobody has let #{@plugin.namespace} message #{@to.to_s.truncate(80).inspect}: a person does, with hob:surface:inbox"
    end
    if (problem = @plugin.unavailable_to(row.agent))
      raise NotAllowed, problem
    end

    row
  end

  # The realm the message travels at, the one agents' messages do, once the
  # agent is found to take messages from it.
  def tier!(agent)
    tier = Capability.enabled.find_by(name: CAPABILITY)&.realm
    raise NotAllowed, "#{CAPABILITY} is off on this hob" if tier.nil?
    return tier if agent.takes_messages_from?(tier)

    raise NotAllowed, "#{agent.name} is cleared above #{tier} and does not accept #{tier} messages"
  end

  def within_limits!(agent)
    sent = ::AgentMessage.where(sender: @plugin.principal, recipient: agent)
    { PER_HOUR => 1.hour, PER_DAY => 1.day }.each do |limit, window|
      next if sent.since(window.ago).count < limit

      raise TooMany, "#{@plugin.namespace} has sent #{agent.name} #{limit} messages in #{window.inspect} already"
    end
  end
end
