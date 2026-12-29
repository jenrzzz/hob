# The smallest household that exercises every code path: three realms, a
# configured provider, a fallback and an unconfigured one, the roles the
# tests need, a principal with a key.
module HobWorld
  ROLE_CHAINS = {
    "chat-default" => [ { "provider" => "anthropic", "model" => "claude-sonnet-5", "params" => { "max_tokens" => 4096 } } ],
    "extractor" => [ { "provider" => "anthropic", "model" => "claude-sonnet-5" },
                     { "provider" => "backup", "model" => "gpt-test" } ],
    "interviewer" => [ { "provider" => "anthropic", "model" => "claude-opus-4-7", "strict" => true,
                         "params" => { "thinking" => { "type" => "adaptive" } } } ],
    "strict-offline" => [ { "provider" => "offline", "model" => "nope", "strict" => true },
                          { "provider" => "anthropic", "model" => "claude-sonnet-5" } ],
    "ward-triage" => [ { "provider" => "anthropic", "model" => "claude-sonnet-5" } ],
    "weather-writer" => [ { "provider" => "anthropic", "model" => "claude-sonnet-5" } ],
    "lenient-offline" => [ { "provider" => "offline", "model" => "nope" },
                           { "provider" => "anthropic", "model" => "claude-sonnet-5" } ]
  }.freeze

  def seed_world!
    ENV["HOB_TEST_ANTHROPIC_KEY"] = "test-key"
    ENV["HOB_TEST_BACKUP_KEY"] = "test-key"
    ENV.delete("HOB_TEST_OFFLINE_KEY")

    [ %w[household 0], %w[personal 1], %w[intimate 2] ].each do |slug, rank|
      Realm.find_or_create_by!(slug: slug) { |r| r.rank = rank.to_i }
    end
    Realm.reset_cache!

    Provider.find_or_create_by!(slug: "anthropic") { |p| p.kind = "anthropic"; p.config = { "api_key_env" => "HOB_TEST_ANTHROPIC_KEY" } }
    Provider.find_or_create_by!(slug: "backup") { |p| p.kind = "openai_compat"; p.config = { "api_key_env" => "HOB_TEST_BACKUP_KEY", "base_url" => "http://backup.test" } }
    Provider.find_or_create_by!(slug: "offline") { |p| p.kind = "anthropic"; p.config = { "api_key_env" => "HOB_TEST_OFFLINE_KEY" } }

    ROLE_CHAINS.each { |role, chain| ModelRole.find_or_create_by!(role: role) { |mr| mr.chain = chain } }
    ModelPrice.find_or_create_by!(model: "claude-sonnet-5") { |p| p.input = 3; p.output = 15; p.cache_read = 0.3; p.cache_write = 3.75 }

    @principal = Principal.find_or_create_by!(name: "tester") { |p| p.kind = "human"; p.max_clearance = "intimate" }
    @token = ApiKey.issue!(principal: @principal, surface: "test", default_clearance: "intimate")
  end

  # The voice plane (CASTS.md): the provider, the roles, a writer, and
  # FakeVoice behind Voice::ElevenLabs.transport. -> the fake
  def voice!
    ENV["HOB_TEST_ELEVENLABS_KEY"] = "xi-test"
    Provider.find_or_create_by!(slug: "elevenlabs") { |p| p.kind = "elevenlabs"; p.config = { "api_key_env" => "HOB_TEST_ELEVENLABS_KEY" } }
    { "voice-dialogue" => "eleven_v4", "voice-sound" => "eleven_text_to_sound_v2", "voice-music" => "music_v1" }.each do |role, model|
      ModelRole.find_or_create_by!(role: role) { |mr| mr.chain = [ { "provider" => "elevenlabs", "model" => model } ] }
    end
    ModelRole.find_or_create_by!(role: "cast-writer") { |mr| mr.chain = [ { "provider" => "anthropic", "model" => "claude-sonnet-5" } ] }
    FakeVoice.new.tap { |fake| Voice::ElevenLabs.transport = fake.to_proc }
  end

  # A cast row (CASTS.md).
  def cast!(slug = "briefing", realm: "personal", **config)
    Cast.create!(slug: slug, title: "The Morning Hob", description: "The day's news, talked through.", realm: realm,
                 config: { "theme_seconds" => 16 }.merge(config.deep_stringify_keys))
  end

  # An external agent (SENTINEL.md) with a key at the given clearance.
  # -> [principal, token]
  def agent(name = "muse", clearance: "household")
    principal = Principal.find_or_create_by!(name: name) { |p| p.kind = "agent"; p.max_clearance = clearance }
    [ principal, ApiKey.issue!(principal: principal, surface: name, default_clearance: clearance) ]
  end

  def native_capabilities!
    %w[sentinel-reviewer sentinel-steward sentinel-releaser].each do |role|
      ModelRole.find_or_create_by!(role: role) { |mr| mr.chain = [ { "provider" => "anthropic", "model" => "claude-sonnet-5" } ] }
    end
    Sentinel::Native.sync!
  end

  # The forge worker principal (SENTINEL.md) that build missions go to.
  def forge!(name = "forge")
    principal = Principal.find_or_create_by!(name: name) { |p| p.kind = "worker"; p.max_clearance = "intimate" }
    [ principal, ApiKey.issue!(principal: principal, surface: name, default_clearance: "intimate") ]
  end

  # The charter: what the steward may do for `agent` (nil: every agent).
  def charter!(agent, effect, **attrs)
    policy!(agent, Sentinel::Steward::CHARTER, effect, **attrs)
  end

  def policy!(agent, capability, effect, **attrs)
    SentinelPolicy.create!(principal: agent, capability: capability, effect: effect, **attrs)
  end

  # A todo backend row (TODOS.md). The default kind is the in-memory Fake,
  # which exists only in the test environment; its todos live in
  # Todos::Backends::Fake.store(name) until Fake.reset!.
  def todo_backend(name = "house", realm: "household", kind: "fake", owner: @principal, **attrs)
    TodoBackend.create!(name: name, kind: kind, realm: realm, principal: owner, **attrs)
  end

  # A budget backend row (BUDGET.md). There is no fake kind: the ynab adapter
  # is pointed at FakeYnab (test/support/fake_ynab.rb) through its transport.
  def budget_backend(name = "house-ynab", realm: "household", owner: @principal, plan: "plan-1", **config)
    BudgetBackend.create!(name: name, kind: "ynab", realm: realm, principal: owner,
                          config: { "plan" => plan, "key_env" => "HOB_TEST_YNAB_TOKEN" }.merge(config.stringify_keys))
  end

  # A calendar backend row (CALENDARS.md). There is no fake kind: the
  # adapters are pointed at FakeCalendars (test/support/fake_calendars.rb)
  # through Calendars::Backends::Base.transport.
  def calendar_backend(name = "family-ics", kind: "ics", realm: "household", owner: @principal, **config)
    defaults = kind == "ics" ? { "url" => "https://example.test/#{name}.ics" } : { "username" => "jenner@fastmail.test", "key_env" => "HOB_TEST_CALDAV_KEY" }
    CalendarBackend.create!(name: name, kind: kind, realm: realm, principal: owner, config: defaults.merge(config.stringify_keys))
  end

  # A mail backend row (MAIL.md). There is no fake kind: the adapters are
  # pointed at FakeJmap (test/support/fake_jmap.rb) through
  # Email::Backends::Base.transport.
  def mail_backend(name = "jenner-fastmail", kind: "fastmail", realm: "personal", owner: @principal, **config)
    defaults = { "key_env" => "HOB_TEST_JMAP_TOKEN" }
    defaults["url"] = "https://jmap.example.test/session" if kind == "jmap"
    MailBackend.create!(name: name, kind: kind, realm: realm, principal: owner, config: defaults.merge(config.stringify_keys))
  end

  # A text backend row (TEXTS.md). There is no fake kind: the herald adapter
  # is pointed at FakeHerald (test/support/fake_herald.rb) through its transport.
  def text_backend(name = "jenner-messages", realm: "personal", owner: @principal, **config)
    TextBackend.create!(name: name, kind: "herald", realm: realm, principal: owner,
                        config: { "url" => "http://mini.test:8379", "key_env" => "HOB_TEST_HERALD_KEY" }.merge(config.stringify_keys))
  end

  # A note backend row (NOTES.md). There is no fake kind: the quire adapter
  # is pointed at FakeQuire (test/support/fake_quire.rb) through its transport.
  def note_backend(name = "jenner-notes", realm: "personal", owner: @principal, agent: nil, enabled: true, **config)
    NoteBackend.create!(name: name, kind: "quire", realm: realm, principal: owner, agent: agent, enabled: enabled,
                        config: { "url" => "http://mini.test:8380", "key_env" => "HOB_TEST_QUIRE_KEY" }.merge(config.stringify_keys))
  end

  # A browser row (BROWSE.md). The default kind is the in-memory Fake,
  # whose pages live in Browse::Backends::Fake.site(name) until Fake.reset!.
  def browser(name = "mini", realm: "personal", kind: "fake", owner: @principal, **attrs)
    Browser.create!(name: name, kind: kind, realm: realm, principal: owner, **attrs)
  end

  # A shell host row (SHELL.md). The default kind is the in-memory Fake,
  # whose machine lives in Shells::Backends::Fake.machine(name) until Fake.reset!.
  def shell_host(name = "box", realm: "household", kind: "fake", owner: @principal, agent: nil, **attrs)
    ShellHost.create!(name: name, kind: kind, realm: realm, principal: owner, agent: agent,
                      config: { "host" => "#{name}.test", "user" => "hob" }, **attrs)
  end

  # A code repo row (CODE.md), kept for an agent.
  def code_repo(name = "workshop", agent:, repo: "jenrzzz/workshop", realm: "personal", owner: @principal, **attrs)
    CodeRepo.create!(name: name, repo: repo, realm: realm, principal: owner, agent: agent, **attrs)
  end

  # Runs a block the way a request from `principal` at `realm` would.
  # A console row (KVM.md). The default kind is the in-memory Fake, whose
  # device lives in Consoles::Backends::Fake.device(name) until Fake.reset!.
  def kvm(name = "jenner-mac", realm: "personal", kind: "fake", owner: @principal, **attrs)
    Console.create!(name: name, kind: kind, realm: realm, principal: owner, **attrs)
  end

  # A display row (DISPLAY.md), active and owned by the test person.
  def display!(name = "desk-trmnl", model: "trmnl_og", realm: "personal", status: "active", **attrs)
    Display.create!(name: name, model: model, realm: realm, status: status, owner: @principal,
                    mac: (model.start_with?("trmnl") ? "AA:BB:CC:00:00:#{format('%02X', Display.count)}" : nil), **attrs)
  end

  def board!(name = "calendar", kind: "view", realm: "household", config: { "view" => "clock" }, **attrs)
    DisplayBoard.create!(name: name, kind: kind, realm: realm, owner: @principal, config: config, **attrs)
  end

  # limner, faked: every request it is sent, and a distinct BMP for each
  # distinct request. -> the list of requests, which grows.
  def limner!
    calls = []
    Displays::Limner.transport = lambda do |body|
      calls << body
      bytes = Displays::Bmp.blank(body["width"], body["height"]) + Digest::SHA256.digest(JSON.generate(body))
      [ 200, bytes, {} ]
    end
    calls
  end

  def as(principal, realm:, surface: principal.name)
    Clearance.with(realm) do
      Current.set(principal: principal, surface: surface, clearance: realm) { yield }
    end
  end

  def clearance!(realm)
    conn = ActiveRecord::Base.connection
    conn.execute("SET app.clearance = #{conn.quote(realm)}")
  end

  def conversation(realm: "personal", kind: "chat")
    Conversation.create!(surface: "test", realm: realm, taint_realm: realm, kind: kind)
  end

  def persona(key, system_core: "You are #{key}.", instruction: nil, model_role: nil)
    Persona.create!(key: key, name: key.capitalize, model_role: model_role,
                    prompt: { "system_core" => system_core, "instruction" => instruction }.compact)
  end

  # What the recall stage told the model it remembers on a call: said after
  # history, as a message of its own ("" when it said nothing).
  def recalled(call = @fake.calls.last)
    call.messages.filter_map { |m| m["content"].to_s if m["role"] == "user" && m["content"].to_s.start_with?("## What you remember") }.join
  end

  def user_message(text)
    { "role" => "user", "content" => text }
  end
end
