# One chat turn on a DAG branch: append the user node (if any), assemble
# context, call the gateway, append the assistant node(s), advance the ref.
# Streams deltas to the caller's block when given (the SSE path); otherwise
# blocks until done.
#
# The assistant speaks at whatever the branch head is (B2): a fresh user node
# when `content` is given, the existing head otherwise — including an
# assistant node, which is how an interview steps down a stuck question.
#
# With `tools`, the model may stop to ask for one (C): the calls land as
# tool_call nodes, the turn ends with Result#tool_calls set, and the caller
# comes back with `tool_results` for the next turn.
#
# With memory on (MEMORY.md), hob also offers its own native tools (recall,
# remember) and executes them here: a round whose calls are all native loops
# server-side, re-assembling and asking again, up to max_iterations; a round
# mixing native and client calls answers the native ones in the DAG and hands
# back only the client ones.
class ChatTurn
  DEFAULT_ROLE = "chat-default".freeze
  # Appended to the retry only (never a node, never in the snapshot) when a
  # reply came back empty: a normal stop with no text and no tool call.
  EMPTY_NUDGE = "(hob: your reply came back empty. Answer now, in words, or with a tool call if you meant to act.)".freeze
  UNIT_KEYS = %w[input_tokens output_tokens cache_read_tokens cache_creation_tokens].freeze

  Result = Struct.new(:user_node, :assistant_nodes, :tool_call_nodes, :native, :snapshot, :response, :units,
                      :cost, :rounds, keyword_init: true) do
    def assistant_node
      assistant_nodes.last
    end

    def tool_calls
      tool_call_nodes.map(&:tool_call)
    end

    def tool_calls?
      tool_call_nodes.any?
    end

    def status
      tool_calls? ? "tool_calls" : "success"
    end
  end

  # Receives (:call | :result, payload) as native tools run (the SSE path).
  attr_accessor :on_native

  # regenerate_at: hash of an existing node — reply again under it, so the
  # new reply lands as a *sibling* of prior ones (a swipe).
  # tools / tool_choice / tool_results / max_iterations: see ToolExchange.
  # content: a string, or text/image blocks (Attachments).
  # memory: true | false | { recall, tools, budget, about } (Memory::Scope).
  # with: who the turn is with, when it is not the key's own principal
  # (Assembly::Counterpart): a ref, or { name, about } for a guest.
  def initialize(conversation:, branch:, content: nil, persona: nil, personas: nil, context: nil,
                 instruction: nil, role: nil, regenerate_at: nil, preset: nil, situation: nil,
                 tools: nil, tool_choice: nil, tool_results: nil, max_iterations: nil, memory: nil, with: nil)
    @conversation = conversation
    @branch = branch
    @content = content
    @personas = Array(personas.presence || persona).compact
    @context = context
    @instruction = instruction
    @situation = situation
    @regenerate_at = regenerate_at
    @preset = preset
    @role = role || @personas.filter_map(&:model_role).first || DEFAULT_ROLE
    @tools = Array(tools).presence
    @tool_choice = tool_choice
    @tool_results = Array(tool_results).presence
    @max_iterations = (max_iterations || ToolExchange::DEFAULT_MAX_ITERATIONS).to_i
    @memory_request = memory
    @counterpart = Assembly::Counterpart.resolve(with)
  end

  def call(&stream)
    # Talking to her wakes her (PersonaLife::Sleep): the rest of the night is lost.
    @personas.each { |persona| PersonaLife::Sleep.of(persona).wake!(reason: "message", by: Current.principal&.name) }
    scope = Memory::Scope.build(personas: @personas, conversation: @conversation, request: @memory_request)
    # What she says she'll go and do is kept from a conversation (PersonaLife::Errands).
    errands = PersonaLife::Errands::Tools.build(personas: @personas)
    # A stretch of her home may be given a room of its own (PersonaLife::RoomFromHome).
    room = PersonaLife::RoomFromHome::Tools.build(personas: @personas, conversation: @conversation, branch: @branch)
    native = NativeTools.build(personas: @personas, conversation: @conversation, scope: scope, counterpart: @counterpart,
                               extra: [ errands, room ].compact)
    tools = native ? native.declare(@tools).presence : @tools

    user_node, anchor = resolve_anchor
    assistant_nodes = []
    outcomes = []
    units = Hash.new(0)
    cost = nil
    rounds = 0
    # A slip she is under with whoever this is (Slip): which her writes is
    # drawn each round, and may change partway through a reply.
    mind = Slip::Mind.for(personas: @personas, counterpart: @counterpart, conversation: @conversation)

    loop do
      rounds += 1
      mind&.round!
      assembly = assemble(anchor, scope, mind)

      unless %w[user tool].include?(assembly.messages.last&.dig("role"))
        raise Gateway::Invalid, "nothing for the assistant to answer: give content or an instruction"
      end

      # An empty reply (a normal stop, nothing said) is asked once more.
      writer = mind&.altered?
      responses = [ ask(assembly, tools, anchor, stream, mind: mind) ]
      responses << ask(assembly, tools, anchor, stream, nudge: true, mind: mind) if responses.last.empty? && !responses.last.cut?

      # hob hung up at a seam: the other her goes on from what is written,
      # under her own sheet, and the pieces are one reply.
      parts = []
      while responses.last.cut?
        parts << [ parts.empty? ? responses.last.content.lstrip : responses.last.content, writer ]
        writer = mind.altered?
        assembly = assemble(anchor, scope, mind)
        responses << ask(assembly, tools, anchor, stream, mind: mind, said: parts.sum("") { |text, _| text })
      end
      response = responses.last
      if parts.any?
        # Nothing more came: the reply ends where it was cut.
        response = responses[-2] if response.refused?
        parts << [ response.content, writer ] unless response.cut?
        response.content = parts.sum("") { |text, _| text }
      end
      tag = Slip.tag(mind&.slip, parts.presence || [ [ response.content, writer ] ]) || {}

      if response.refused?
        raise Gateway::Refused, response.empty? ? "the model replied with nothing, twice" : "the model declined to reply"
      end

      responses.each do |r|
        r.units.each { |k, v| units[k] += v.to_i }
        cost = r.cost && (cost || 0) + r.cost
      end

      parent_hash = anchor&.content_hash || MessageNode::ROOT
      new_text = response.content.strip.empty? ? [] : append_reply(response, parent_hash: parent_hash, snapshot: assembly.snapshot, tag: tag)
      assistant_nodes.concat(new_text)
      parent_hash = new_text.last.content_hash if new_text.any?

      unless response.tool_calls?
        @branch.advance!(new_text.last) if new_text.any?
        return result(user_node, assistant_nodes, [], outcomes, assembly, response, units, cost, rounds)
      end

      call_nodes = ToolExchange.append_calls!(
        conversation: @conversation, parent_hash: parent_hash, calls: response.tool_calls,
        meta: response.meta.merge(writer ? { Slip::TAG => { "id" => mind.slip.id } } : {}),
        snapshot_digest: assembly.snapshot.digest,
        reasoning: new_text.empty? ? response.reasoning : nil
      )
      @branch.advance!(call_nodes.last)

      client_nodes, settled = ToolExchange.settle_native!(
        conversation: @conversation, branch: @branch, call_nodes: call_nodes, native: native, on_native: on_native
      )
      outcomes.concat(settled)
      if client_nodes.any? || settled.empty?
        return result(user_node, assistant_nodes, client_nodes, outcomes, assembly, response, units, cost, rounds)
      end

      # Only native calls: ask again with their results. The cap makes the
      # model answer (tool_choice none) once the rounds are spent; this guard
      # is for a provider that ignores it.
      raise Gateway::Invalid, "the model kept calling tools past max_iterations" if rounds > @max_iterations + 1

      anchor = @branch.head
    end
  end

  private

  def assemble(anchor, scope, mind)
    Assembly::Pipeline.new(
      conversation: @conversation, head: anchor, personas: @personas, context: @context,
      instruction: @instruction, preset: @preset, situation: @situation, memory: scope, counterpart: @counterpart,
      slip: mind&.over
    ).assemble
  end

  # One model call for this round. nudge: the retry after an empty reply,
  # with EMPTY_NUDGE after the assembled messages and a ledger mark.
  # mind: a slip's (Slip::Mind), which may hang up on the reply at a seam.
  # said: what this reply had written when it was cut; the call goes on
  # from it (Slip::GO_ON), and neither is a node.
  #
  # The altered her is asked of her writer's role when hob has one
  # (Slip.writer). A call that role fails or declines before a word of it
  # was heard is asked of her own, under the same prompt: a slip never
  # costs her a reply.
  def ask(assembly, tools, anchor, stream, nudge: false, mind: nil, said: nil)
    messages = assembly.messages
    messages += [ { "role" => "user", "content" => EMPTY_NUDGE } ] if nudge
    if said.present?
      messages += [ { "role" => "assistant", "content" => said.rstrip }, { "role" => "user", "content" => Slip::GO_ON } ]
    end
    metadata = {}
    metadata["retry"] = "empty reply" if nudge
    metadata["seam"] = true unless said.nil?
    heard = false
    complete = lambda do |role, mark = {}|
      Gateway.complete(
        role: role, system: assembly.system_blocks, messages: messages,
        tools: tools, tool_choice: tool_choice_for(anchor, tools),
        params: @preset&.params || {}, operation: "chat",
        ref: "conversation/#{@conversation.id}", snapshot: assembly.snapshot.digest,
        realm: @conversation.taint_realm, metadata: metadata.merge(mark), cut: mind && ->(text) { mind.cut(text) }
      ) do |type, text|
        next unless type == :delta

        heard = true
        stream&.call(text)
      end
    end

    writer = (Slip.writer(@role) if mind&.altered?)
    return complete.call(@role) unless writer

    begin
      response = complete.call(writer)
      return response if heard || response.empty? || !response.refused?
    rescue Gateway::Error
      raise if heard
    end
    complete.call(@role, "fell_back_from" => writer)
  end

  def result(user_node, assistant_nodes, client_nodes, outcomes, assembly, response, units, cost, rounds)
    Result.new(user_node: user_node, assistant_nodes: assistant_nodes, tool_call_nodes: client_nodes,
               native: outcomes.map { |o| { "id" => o.call["id"], "name" => o.call["name"], "arguments" => o.call["arguments"],
                                            "content" => o.content, "error" => o.error } },
               snapshot: assembly.snapshot, response: response, units: units.to_h, cost: cost, rounds: rounds)
  end

  # -> [new user node or nil, the node the reply hangs under (nil = root)]
  def resolve_anchor
    if @tool_results
      raise Gateway::Invalid, "content and tool_results are exclusive" if @content.present?

      nodes = ToolExchange.append_results!(conversation: @conversation, head: @branch.head, results: @tool_results)
      @branch.advance!(nodes.last)
      [ nil, nodes.last ]
    elsif @regenerate_at
      node = @conversation.message_nodes.find(@regenerate_at)
      @branch.advance!(node)
      [ node.role == "user" ? node : nil, node ]
    elsif @content.present?
      text, attachments = Attachments.ingest(@content, realm: @conversation.realm)
      node = MessageNode.append!(
        conversation: @conversation, parent_hash: @branch.head_hash, role: "user", content: text, attachments: attachments
      )
      @branch.advance!(node)
      [ node, node ]
    else
      [ nil, @branch.head ]
    end
  end

  # Past the iteration cap the tools stay declared (providers require it
  # when the history holds calls) but the model may not call them.
  def tool_choice_for(anchor, tools)
    return nil unless tools
    return "none" if ToolExchange.rounds(anchor) >= @max_iterations

    @tool_choice
  end

  # A single persona sometimes self-tags anyway; the speaker column already
  # carries the attribution. An ensemble reply splits into a chain of
  # speaker-attributed nodes, tokens recorded on the last. The turn's thinking
  # blocks ride on the first node (Transcript replays them).
  def append_reply(response, parent_hash:, snapshot:, tag: {})
    keys = @personas.map(&:key)
    segments = Assembly::Ensemble.split(response.content, keys)
    segments = [ [ nil, response.content.strip ] ] if segments.empty?

    segments.each_with_index.map do |(speaker, text), index|
      last = index == segments.size - 1 && !response.tool_calls?
      meta = last ? response.meta : response.meta.except(*UNIT_KEYS)
      meta = meta.merge("segment" => index + 1, "segments" => segments.size) if segments.size > 1
      meta = meta.merge("reasoning" => response.reasoning) if index.zero? && response.reasoning
      # Which characters the altered her wrote only holds for a reply kept whole.
      meta = meta.merge(segments.one? ? tag : tag.transform_values { |t| t.slice("id") })
      node = MessageNode.append!(
        conversation: @conversation, parent_hash: parent_hash,
        role: "assistant", speaker: speaker, content: text, meta: meta,
        prompt_snapshot_hash: snapshot.digest
      )
      parent_hash = node.content_hash
      node
    end
  end
end
