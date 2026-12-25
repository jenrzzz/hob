class ApplicationController < ActionController::API
  # Agent principals (SENTINEL.md) reach only the actions a controller lists
  # here — the sentinel's own endpoints and the mission queue. Everything
  # else answers 403, so an external AI's key structurally cannot call the
  # model-facing API; it has to ask.
  class_attribute :agent_actions, default: []

  before_action :authenticate!
  before_action :gate_agents!
  before_action :keep_dream_door
  around_action :with_clearance

  rescue_from ActiveRecord::RecordNotFound do
    render json: { error: "not found" }, status: :not_found
  end

  # Gateway outcomes map onto HTTP once, here (EXTRACTION.md A6, §4).
  rescue_from Gateway::Invalid, ActiveRecord::RecordInvalid, ArgumentError do |e|
    render json: { error: e.message }, status: :unprocessable_entity
  end

  rescue_from Gateway::Refused do |e|
    render json: { status: "refused", error: e.message }, status: :ok
  end

  rescue_from Gateway::RateLimited do |e|
    response.headers["Retry-After"] = e.retry_after.to_s if e.retry_after
    render json: { error: e.message, status: "rate_limited" }, status: :service_unavailable
  end

  rescue_from Gateway::Unavailable do |e|
    render json: { error: e.message, status: "unavailable" }, status: :service_unavailable
  end

  # Declared after Unavailable, which it is, so this one wins.
  rescue_from Gateway::LimitReached do |e|
    render json: { error: e.message, status: "limit_reached" }, status: :service_unavailable
  end

  # 502 is also what a todo backend's failure, a push that APNs refused, and a
  # proxy in front of a restarting hob answer; the status says which this is.
  rescue_from Gateway::Unauthorized do |e|
    render json: { error: "provider rejected hob's credentials: #{e.message}", status: "unauthorized" }, status: :bad_gateway
  end

  private

  def authenticate!
    token = request.authorization.to_s.delete_prefix("Bearer ")
    key = ApiKey.authenticate(token)
    return render json: { error: "unauthorized" }, status: :unauthorized if key.nil?

    Current.api_key = key
    Current.principal = key.principal
    Current.surface = key.surface
    Current.clearance = requested_clearance(key)
    key.update_column(:last_used_at, Time.current)
  end

  # A dream's conversation is hers (DreamDoor): whatever route reads one
  # (its messages, branches, nodes, events, the completion), a person's
  # request opens it with the header, is logged to her, and nobody else's does.
  def keep_dream_door
    Current.dreams_open = request.headers[DreamDoor::HEADER].to_s.strip.downcase == DreamDoor::OPEN
    return unless DreamDoor.applies?

    id = params[:conversation_id].presence || (params[:id].presence if %w[conversations completions].include?(controller_name))
    conversation = id && Conversation.find_by(id: id)
    return unless DreamDoor.conversation?(conversation)
    return render(json: { error: DreamDoor::Shut.new("conversation #{conversation.id}").message }, status: :forbidden) if DreamDoor.shut?

    DreamDoor.opened_conversation!(conversation)
  end

  def gate_agents!
    return unless Current.principal.agent?
    return if agent_actions == :all || Array(agent_actions).map(&:to_s).include?(action_name)

    render json: { error: "agents act through the sentinel: POST /v1/sentinel/requests" }, status: :forbidden
  end

  # Deciding requests and managing policies, capabilities, and missions is
  # for people, not for the agents being gated or the surfaces they act on.
  def require_trusted!
    return if Current.principal.trusted?

    render json: { error: "this action needs a person's key" }, status: :forbidden
  end

  # What a person's key must not do on its own, in case it is not in their
  # hands: a passkey, used in the last few minutes (V1::ElevationsController).
  def require_elevated!
    return if Current.principal.trusted? && Current.api_key.elevated?

    render json: { error: "confirm it's you with your passkey first", status: "elevation_required" }, status: :forbidden
  end

  # Posting a report to the ward is for its worker, or a person; never an
  # agent or a surface.
  def require_worker_or_person!
    return if Current.principal.trusted? || Current.principal.kind == "worker"

    render json: { error: "this action needs a worker's or a person's key" }, status: :forbidden
  end

  # Hold the request up to `wait` seconds (cap 30) until the block is
  # truthy, for pollers that would rather wait than spin. Returns the
  # block's last value.
  def long_poll(wait)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + wait.to_i.clamp(0, 30)
    loop do
      return nil if client_gone?

      value = yield
      return value if value
      return nil if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

      sleep 1
    end
  end

  # Whether the caller hung up while we held its request: the proxy closes
  # its connection to us when its own client goes, so the socket reads EOF.
  # A peek, so a pipelined request behind this one is left where it is.
  # False when the server gives us no socket to ask.
  def client_gone?
    socket = request.env["puma.socket"]
    return false unless socket.respond_to?(:recv_nonblock)

    peeked = socket.recv_nonblock(1, Socket::MSG_PEEK, exception: false)
    peeked.nil? || peeked == ""
  rescue IOError, SystemCallError
    true
  end

  # request clearance = min(key default, principal grant, explicit cap).
  # X-Hob-Clearance can only lower — an unknown or higher realm is ignored.
  def requested_clearance(key)
    base = key.clearance
    cap = request.headers["X-Hob-Clearance"]
    return base if cap.blank?

    begin
      [ base, cap ].min_by { |slug| Realm.rank_of(slug) }
    rescue ArgumentError
      base
    end
  end

  # RLS reads current_setting('app.clearance'); unset means no rows (fail
  # closed). Session-level SET + RESET rather than SET LOCAL because streaming
  # actions can't hold one transaction open for a whole model response.
  def with_clearance
    connection = ActiveRecord::Base.connection
    connection.execute("SET app.clearance = #{connection.quote(Current.clearance)}")
    yield
  ensure
    ActiveRecord::Base.connection.execute("RESET app.clearance")
  end

  def clearance_rank
    Realm.rank_of(Current.clearance)
  end

  # A new conversation's realm: requested or the key's clearance, never above it.
  def requested_realm
    realm = params[:realm].presence || Current.clearance
    raise Gateway::Invalid, "realm above clearance" if Realm.rank_of(realm) > clearance_rank

    realm
  end

  def streaming_requested?
    request.headers["Accept"].to_s.include?("text/event-stream")
  end

  def node_json(node)
    return nil if node.nil?

    # Thinking blocks stay on the node for replay; callers get only that
    # there were some.
    meta = node.meta.key?("reasoning") ? node.meta.except("reasoning").merge("thinking" => true) : node.meta
    { hash: node.content_hash, parent: node.parent_hash, role: node.role, speaker: node.speaker,
      kind: node.kind, content: node.content, attachments: node.attachments.presence, meta: meta,
      snapshot: node.prompt_snapshot_hash, created_at: node.created_at }.compact
  end

  # A tool_call node as the caller sees it: the call plus where it lives.
  # (Only client calls are ever pending; native ones are answered by hob.)
  def tool_call_json(node)
    node.tool_call.merge("node" => node.content_hash)
  end

  # Free-form JSON params (schemas, tool definitions, metadata) arrive as
  # ActionController::Parameters; hand them back as plain hashes.
  def hash_param(name)
    value = params[name]
    return nil if value.blank?

    value.respond_to?(:permit!) ? value.permit!.to_h : value.to_h
  end

  # content: a string, or a list of text/image blocks (Attachments).
  def content_param(value = params[:content])
    return value if value.nil? || value.is_a?(String)

    deep_plain(value)
  end

  def deep_plain(value)
    case value
    when ActionController::Parameters then value.permit!.to_h
    when Array then value.map { |v| deep_plain(v) }
    else value
    end
  end

  # memory: true | false | { recall, tools, budget, about }
  def memory_param
    value = params[:memory]
    return nil if value.nil?
    return value if [ true, false ].include?(value)
    return value == "true" if %w[true false].include?(value)

    deep_plain(value)
  end

  # A native tool's step, on the stream.
  def sse_native(kind, payload)
    sse_write(type: kind == :call ? "native_call" : "native_result", **payload.symbolize_keys)
  end

  def array_param(name)
    value = params[name]
    return nil if value.blank?

    Array(value).map { |v| v.respond_to?(:permit!) ? v.permit!.to_h : v }
  end
end
