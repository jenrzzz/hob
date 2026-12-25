class UsageEvent < ApplicationRecord
  # Everything kept about one call, for a person: the prompt it saw, what it
  # said back, the tools it asked for with their results, and the calls
  # around it. The ledger row is visible whatever the reader's clearance;
  # what the call *said* is filtered by realm, and a dream's is hers
  # (DreamDoor): the reader sees that it ran and what it cost.
  class Detail
    CLIP = 20_000 # characters of a response or a system prompt the app is sent

    attr_reader :event, :payload, :snapshot, :conversation

    def initialize(event)
      @event = event
      @payload = event.payload
      @snapshot = event.snapshot_digest && PromptSnapshot.find_by(digest: event.snapshot_digest)
      @conversation = event.conversation_id && Conversation.find_by(id: event.conversation_id)
      @snapshot = @payload = nil if DreamDoor.conversation?(@conversation)
    end

    # What the model was sent.
    def request = snapshot&.assembled || payload&.request

    # The answers to this call's tool calls, from the conversation's DAG:
    # tool_call_id -> tool_result node. Native tools answered in the same
    # request; a client's answer arrives with its next one.
    def tool_results
      @tool_results ||= begin
        ids = Array(payload&.tool_calls).filter_map { |c| c["id"] }
        if ids.empty? || conversation.nil?
          {}
        else
          conversation.message_nodes.where(kind: "tool_result").where("meta->>'tool_call_id' IN (?)", ids)
                      .index_by { |n| n.meta["tool_call_id"] }
        end
      end
    end

    # Same prompt, more than one attempt: a structured retry or a fallback.
    def attempts
      @attempts ||= event.snapshot_digest ? UsageEvent.where(snapshot_digest: event.snapshot_digest).order(:created_at, :id).to_a : []
    end

    def related
      @related ||= event.ref.present? ? UsageEvent.where(ref: event.ref).recent.limit(40).to_a : []
    end

    def visible?
      event.realm.blank? || Current.clearance.blank? || Realm.rank_of(event.realm) <= Realm.rank_of(Current.clearance)
    end

    def hidden_note = "Recorded at #{event.realm}, above your clearance (#{Current.clearance})."

    # The app's shape. Long text is cut (`more`: how many characters are not
    # there); the admin page has it whole.
    def as_json(*)
      units = event.units.to_h
      event.row_json.merge(
        provider: event.provider, stop_reason: event.stop_reason.presence, ref: event.ref.presence, realm: event.realm.presence,
        snapshot: event.snapshot_digest.presence, error: event.error.presence, metadata: event.metadata.presence,
        input_tokens: units["input_tokens"].to_i, output_tokens: units["output_tokens"].to_i,
        cache_read_tokens: units["cache_read_tokens"].to_i, cache_creation_tokens: units["cache_creation_tokens"].to_i,
        response: response_json, response_note: (response_note if payload.nil?),
        prompt: prompt_json, prompt_note: (prompt_note if request.nil?),
        attempts: attempts.size > 1 ? attempts.map(&:row_json) : [], related: related.size > 1 ? related.map(&:row_json) : []
      ).compact
    end

    private

    def response_json
      return nil if payload.nil?

      { content: text(payload.response_content, CLIP), thinking: text(prose(payload.reasoning), CLIP),
        tool_calls: payload.tool_calls.map { |call| call_json(call) } }.compact
    end

    def call_json(call)
      result = tool_results[call["id"]]
      { id: call["id"], name: call["name"], arguments: Trajectories.clip_values(call["arguments"] || {}),
        result: result && { content: text(result.content), venue: result.meta["venue"] || "client", error: result.meta["error"] ? true : false,
                            duration_ms: result.meta["duration_ms"], attachments: Array(result.attachments).size }.compact }.compact
    end

    def prompt_json
      asked = request or return nil
      { system: text(asked["system"], CLIP), recall: text(asked["recall"], CLIP), schema: asked["schema"].presence, stages: asked["stages"].presence,
        tools: Array(asked["tools"]).map { |t| t.is_a?(Hash) ? t["name"] : t }.compact, messages: Array(asked["messages"]).map { |m| message_json(m.to_h) } }.compact
    end

    def message_json(message)
      { role: message["role"], tool_call_id: message["tool_call_id"], error: message["error"] ? true : false, content: text(prose(message["content"])),
        tool_calls: Array(message["tool_calls"]).map { |c| "#{c['name']}(#{JSON.generate(c['arguments'] || {}).truncate(200)})" },
        attachments: Array(message["attachments"]).size }.compact
    end

    def response_note
      return hidden_note unless visible?
      return "No response: the call failed before one came back." if event.failed? && event.units.to_h["output_tokens"].to_i.zero?

      "Not recorded."
    end

    def prompt_note
      return hidden_note if event.snapshot_digest.present? && !visible?

      texts = event.metadata.to_h["texts"]
      return "An embedding of #{texts.to_i} #{'text'.pluralize(texts.to_i)}; the texts aren't kept here." if texts || event.operation.to_s.start_with?("memory.")

      "Not recorded."
    end

    def prose(value) = value.nil? || value.is_a?(String) ? value : JSON.pretty_generate(value)

    def text(value, limit = Trajectories::CLIP)
      return nil if value.blank?

      shown, more = Trajectories.clip(value, limit)
      { text: shown, more: more }
    end
  end
end
