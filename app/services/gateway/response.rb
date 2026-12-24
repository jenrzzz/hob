module Gateway
  # The normalized outcome of one provider call (A1).
  class Response
    # Anthropic's refusal, OpenAI's content_filter, and Gemini's blocks (as
    # a finishReason or a prompt's blockReason).
    REFUSAL_STOP_REASONS = %w[
      refusal content_filter
      SAFETY RECITATION BLOCKLIST PROHIBITED_CONTENT SPII IMAGE_SAFETY IMAGE_RECITATION
      IMAGE_PROHIBITED_CONTENT MODEL_ARMOR
    ].freeze

    # Anthropic, from the 5.6 models on: the reply stopped without matching
    # the schema. Whatever came back is not to be read or run.
    SCHEMA_FAILED = "schema_enforcement_failed".freeze

    attr_accessor :content, :parsed, :stop_reason, :input_tokens, :output_tokens, :cache_read_tokens,
                  :cache_creation_tokens, :model, :provider, :duration_ms, :tool_calls, :reasoning

    def self.from_transport(result, resolution:, started:)
      new.tap do |r|
        r.content = result.content.to_s
        r.stop_reason = result.stop_reason
        r.reasoning = result.respond_to?(:reasoning) ? result.reasoning.presence : nil
        r.tool_calls = Array(result.tool_calls).map { |tc| tc.to_h.stringify_keys.slice("id", "name", "arguments") }
        r.input_tokens = result.input_tokens.to_i
        r.output_tokens = result.output_tokens.to_i
        r.cache_read_tokens = result.cache_read_tokens.to_i
        r.cache_creation_tokens = result.cache_creation_tokens.to_i
        r.model = result.model.presence || resolution.model
        r.provider = resolution.provider.slug
        r.duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
      end
    end

    # hob hung up mid-reply on purpose (Gateway.complete's `cut`): what came
    # before the cut is the content, and nothing after it was heard.
    def cut?
      stop_reason.to_s == Slip::CUT
    end

    def schema_failed?
      stop_reason.to_s == SCHEMA_FAILED
    end

    # The model stopped to ask the caller to run a tool (C): a distinct,
    # successful outcome. Text before the call, if any, is in `content`.
    def tool_calls?
      tool_calls.present? && !schema_failed?
    end

    # No usable answer: an explicit refusal stop reason, or nothing at all
    # came back (ruby_llm surfaces refusals as empty content). Callers that
    # only need "did it answer" ask this; #empty? tells the two apart.
    def refused?
      return false if tool_calls? || schema_failed?

      REFUSAL_STOP_REASONS.include?(stop_reason.to_s) || content.blank?
    end

    # Nothing came back, yet the model stopped normally (end_turn, stop):
    # it ended its turn without a word, which is not a refusal and usually
    # goes away when asked again. With no stop reason there's no telling,
    # so that stays a refusal.
    def empty?
      return false if tool_calls? || schema_failed? || content.present? || stop_reason.blank?

      !REFUSAL_STOP_REASONS.include?(stop_reason.to_s)
    end

    def status
      if empty? then "empty"
      elsif refused? then "refused"
      elsif tool_calls? then "tool_calls"
      else "success"
      end
    end

    def units
      { "input_tokens" => input_tokens, "output_tokens" => output_tokens,
        "cache_read_tokens" => cache_read_tokens, "cache_creation_tokens" => cache_creation_tokens }
    end

    def cost
      ModelPrice.cost_for(model: model, units: units)
    end

    # What lands in an assistant node's meta.
    def meta
      units.merge("model" => model, "provider" => provider, "stop_reason" => stop_reason,
                  "duration_ms" => duration_ms).compact
    end
  end
end
