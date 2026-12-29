# What the simulator's hob holds (clients/ios/bin/sim server): one of each
# thing the companion app draws, every status and both kinds, with long and
# empty fields among them. Run by bin/rails runner against the loop's own
# database, which it empties of petitions and requests first.
#
# The agents, asks, and answers are invented.

database = ActiveRecord::Base.connection.current_database
abort "sample.rb empties petitions and requests: it only runs on hob_ios_development, not #{database}" unless database == "hob_ios_development"

Clearance.with("intimate") do
  AuthorizationClaim.delete_all
  SentinelRequest.delete_all
  GuidanceChange.delete_all
  Petition.delete_all

  jenner = Principal.find_by!(name: "jenner")
  agents = %w[muse skipsy forge].index_with do |name|
    Principal.find_or_create_by!(name: name) { |p| p.kind = "agent"; p.max_clearance = "personal" }
  end

  # Rules made by deciding the last lot, so every grant starts as a new one.
  SentinelPolicy.where(principal: agents.values).destroy_all

  # Poll venue: allowing one here queues a mission nobody leases, and nothing leaves the machine.
  capability = lambda do |name, description, kind|
    Capability.find_or_create_by!(name: name) do |c|
      c.description = description
      c.kind = kind
      c.realm = "personal"
      c.venue = "poll"
      c.config = { "assignee" => "forge" }
    end
  end
  send_mail = capability.call("sample.mail.send", "Send a message from the household's address", "act")
  read_calendar = capability.call("sample.calendar.read", "Read the household's calendar", "read")
  unlock = capability.call("sample.door.unlock", "Unlock the side door for a few minutes", "act")

  petition = lambda do |agent, ago, want, **attrs|
    Petition.create!(principal: agents.fetch(agent), surface: "sample", realm: "personal", want: want,
                     created_at: ago.ago, **attrs)
  end
  request = lambda do |agent, ago, cap, arguments, **attrs|
    SentinelRequest.create!(principal: agents.fetch(agent), surface: "sample", realm: "personal", capability: cap,
                            arguments: arguments, created_at: ago.ago, **attrs)
  end
  by_person = { decided_by: "human", decider: jenner }

  # Needs a person
  petition.call("muse", 4.minutes, "Read the family calendar so I can plan dinners around who is home",
                capability_name: "sample.calendar.read", arguments: { "days" => 7 },
                reason: "Three dinners this month were cooked for people who were out.",
                action: "refer", decided_by: "steward", decided_at: 3.minutes.ago, effect: "review",
                rationale: "Reading a calendar is low risk, but this one holds medical appointments. A person should say how much of it muse sees.",
                review: { "verdict" => "grant", "rationale" => "Low risk; the calendar is sensitive." },
                spec: { "constraints" => { "days" => { "max" => 14 } }, "limits" => { "per_day" => 24 }, "guidance" => "Dinner planning only." })
  request.call("muse", 11.minutes, send_mail,
               { "to" => "school-office@example.com", "subject" => "Thursday pickup",
                 "body" => "Hello,\n\nA grandparent will collect the children on Thursday at 2:45 instead of the bus. Could you confirm you have them on the pickup list?\n\nThank you." },
               reason: "The pickup changed and the school needs to hear before noon.",
               decision: "escalate", decided_by: "reviewer", decided_at: 10.minutes.ago,
               rationale: "It speaks for the family to the school about who may collect the children.",
               review: { "verdict" => "escalate", "rationale" => "Consequential and hard to take back." })
  request.call("skipsy", 2.hours, unlock, { "minutes" => 10 }) # no reason given: the row falls back to its arguments
  petition.call("skipsy", 26.hours, "Reorder dishwasher tablets when the shelf sensor says there are fewer than ten left, from whichever of the usual shops is cheapest that day, and tell me what it cost",
                capability_name: "shop.reorder", action: "build", decided_by: "steward", decided_at: 25.hours.ago,
                status: "failed", error: "bin/ci exited 1: ShopReorderTest#test_spending_limit expected 40, got nil",
                rationale: "Nothing here can buy anything yet; small enough to build with a spending limit.",
                spec: { "name" => "shop.reorder", "kind" => "act", "realm" => "personal",
                        "description" => "Reorder a household staple from one of the usual shops",
                        "behaviour" => "Prices the item at each shop, orders from the cheapest, and answers with the shop and the total.",
                        "acceptance" => [ "Refuses an order over the spending limit", "Orders nothing when no shop has it" ],
                        "input_schema" => { "type" => "object", "required" => [ "item" ],
                                            "properties" => { "item" => { "type" => "string" }, "spend" => { "type" => "number" } } },
                        "constraints" => { "spend" => { "max" => 40 } }, "limits" => { "per_day" => 1 },
                        "guidance" => "Only things the house already buys." })

  # What a phone draws beside the ask: a photo to mail, a segment to hear, a
  # quote to own or disown, and a grant to widen.
  chunk = ->(type, data) { [ data.bytesize ].pack("N") + type + data + [ Zlib.crc32(type + data) ].pack("N") }
  pixels = (0...240).map { |y| "\0".b + (0...320).map { |x| [ x * 255 / 320, y * 255 / 240, 140 ].pack("C3") }.join }.join
  png = "\x89PNG\r\n\x1A\n".b + chunk.call("IHDR".b, [ 320, 240, 8, 2, 0, 0, 0 ].pack("NNC5")) + chunk.call("IDAT".b, Zlib.deflate(pixels)) + chunk.call("IEND".b, "".b)
  send_files = capability.call("hob.mail.send_files", "Mail files from the household's address", "act")
  mailing = request.call("skipsy", 20.minutes, send_files,
                         { "to" => [ "claims@example.com" ], "subject" => "Damaged suitcase", "body" => "Photos of the damage are attached.",
                           "attachments" => [ { "filename" => "damage.png", "mime_type" => "image/png", "content_base64" => Base64.strict_encode64(png) },
                                              { "filename" => "order.txt", "mime_type" => "text/plain", "content_base64" => Base64.strict_encode64("Order 0000\nOne suitcase, blue") } ] },
                         reason: "You asked me to start the warranty claim.", decision: "escalate", decided_by: "claim", decided_at: 19.minutes.ago,
                         rationale: "The claim holds up, and was picked for a spot check.")
  AuthorizationClaim.create!(principal: agents.fetch("skipsy"), sentinel_request: mailing, realm: "personal", status: "spot_checked",
                             quote: "yes, send them the photos of the suitcase")
  silence = ([ 0xFF, 0xFB, 0x90, 0x00 ].pack("C4") + "\0".b * 413) * 200 # five seconds of mp3 frames
  request.call("muse", 40.minutes, capability.call("cast.segment.submit", "Offer a segment for a cast", "act"),
               { "cast" => "morning", "headline" => "Rain by noon", "transcript" => "Take a coat: rain reaches the house by noon.",
                 "audio_base64" => Base64.strict_encode64(silence) }, reason: "A guest spot in tomorrow's show")
  SentinelPolicy.create!(principal: agents.fetch("skipsy"), capability: "hob.mail.send_files", effect: "confirm", guidance: "Warranty and returns mail only.")
  mail_rule = SentinelPolicy.create!(principal: agents.fetch("muse"), capability: "sample.mail.send", effect: "review", guidance: "School and doctors.",
                                     constraints: { "to" => { "pattern" => "@example\\.com$" } }, limits: { "per_day" => 5 })
  mail_rule.update_scope!(guidance: "School, doctors, and the library.", source: "admin", decided_by: "human", decider: jenner, rationale: "Holds were expiring.")
  petition.call("muse", 50.minutes, "Write to the plumber as well as the school", capability_name: "sample.mail.send", action: "refer",
                decided_by: "steward", decided_at: 49.minutes.ago, effect: "review", rationale: "It widens who hears from the house.",
                review: { "verdict" => "grant" }, spec: { "guidance" => "School, doctors, the library, and tradespeople already used." })

  # Under way, and settled
  petition.call("muse", 5.hours, "Post a summary of the week to the kitchen display", capability_name: "display.post",
                action: "build", status: "building", decided_at: 5.hours.ago, rationale: "Go ahead.", **by_person)
  petition.call("skipsy", 1.day, "Look up a recipe by what is in the fridge", capability_name: "recipes.search",
                action: "build", status: "proposed", decided_by: "steward", decided_at: 1.day.ago,
                pull_request: "https://github.com/example/hob/pull/123", rationale: "Read only, and useful to more than one agent.")
  petition.call("muse", 2.days, "Check whether the washing machine has finished", capability_name: "laundry.status",
                action: "grant", status: "granted", effect: "allow", decided_by: "steward", decided_at: 2.days.ago,
                settled_at: 2.days.ago, rationale: "Read only, about an appliance.")
  petition.call("skipsy", 3.days, "Pay invoices under $50 without asking", capability_name: "bank.pay",
                action: "deny", status: "denied", decided_at: 3.days.ago, settled_at: 3.days.ago,
                rationale: "No agent moves money on its own.", **by_person)
  request.call("muse", 6.hours, read_calendar, { "from" => "2026-01-05", "to" => "2026-01-11" },
               reason: "Planning the week's dinners", status: "completed", decision: "allow", decided_by: "policy",
               decided_at: 6.hours.ago, executed_at: 6.hours.ago,
               result: { "events" => [ { "title" => "Swimming", "at" => "2026-01-06T16:00" }, { "title" => "Dinner out", "at" => "2026-01-09T18:30" } ] })
  request.call("skipsy", 9.hours, send_mail, { "to" => "plumber@example.com", "subject" => "Leaking tap" },
               reason: "Asking for a quote", status: "executing", decision: "allow", decided_at: 9.hours.ago, **by_person)
  request.call("skipsy", 1.day + 2.hours, send_mail, { "to" => "everyone@example.com", "subject" => "Party!" },
               reason: "Invitations", status: "denied", decision: "deny", decided_at: 1.day.ago,
               rationale: "We have not picked a date.", **by_person)
  request.call("muse", 4.days, unlock, { "minutes" => 5 }, reason: "The dog walker is outside", status: "failed",
               decision: "allow", decided_at: 4.days.ago, executed_at: 4.days.ago, error: "The lock did not answer within 30 seconds.", **by_person)

  # Releases (SENTINEL.md): a grant that lets words down a realm, a display
  # to send them to, one held for a person, one read and let through, one refused.
  Sentinel::Native.sync!
  show = Capability.find_by!(name: "display.show")
  Display.find_or_create_by!(name: "desk-screen") do |d|
    d.model = "trmnl_og"; d.realm = "personal"; d.status = "active"; d.owner = jenner; d.mac = "AA:BB:CC:00:00:01"
    d.config = { "audience" => "On the desk, in view on video calls." }
  end
  # What the desk shows: three boards, two in its rotation, a post beside them,
  # and a frame drawn for each (no limner here: bars, as wide as the name is long).
  desk = Display.find_by!(name: "desk-screen")
  DisplayPost.where(display: desk).delete_all
  DisplayFrame.where(display: desk).delete_all
  desk.update!(battery_mv: 4080, rssi: -61, firmware: "1.8.22", last_seen_at: 2.minutes.ago, last_sleep: 300)
  boards = { "calendar" => [ "view", { "view" => "clock" }, jenner ], "bins" => [ "html", { "title" => "Bins", "markdown" => "Glass on Thursday." }, jenner ],
             "rock-facts" => [ "widgets", { "title" => "Rock of the day", "columns" => 2, "widgets" => [
               { "type" => "stat", "label" => "Mohs hardness", "value" => 6 }, { "type" => "text", "markdown" => "Basalt cools fast, so its crystals stay small." } ] },
                               agents.fetch("muse") ] }.map do |name, (kind, config, owner)|
    DisplayBoard.find_or_initialize_by(name: name).tap { |b| b.update!(kind: kind, config: config, owner: owner, realm: "personal", stale_after: 86_400) }
  end
  Displays.set_rotation!(desk, [ { "board" => "calendar", "seconds" => 600 },
                                 { "board" => "rock-facts", "seconds" => 300, "by" => "muse", "when" => { "days" => %w[mon tue wed thu fri], "from" => "09:00", "to" => "18:00" } } ])
  picture = lambda do |label|
    stride = 100
    rows = Array.new(480) do |y|
      bar = (y / 60).odd? && y % 60 > 12 ? [ 60 + (label.sum * (y / 60 + 3)) % 640, 740 ].min : 0
      bits = (0...800).map { |x| x < 6 || x >= 794 || y < 6 || y >= 474 || (x >= 40 && x < 40 + bar) ? "0" : "1" }.join
      [ bits ].pack("B*").ljust(stride, "\x00".b)
    end
    Displays::Bmp.blank(800, 480).byteslice(0, 62) + rows.reverse.join
  end
  (boards.map { |b| [ "board:#{b.id}", b.name ] } + [ %w[clock clock] ]).each do |source, title|
    bytes = picture.call(title)
    DisplayFrame.create!(display: desk, source: source, source_digest: "sample", digest: DisplayFrame.digest_of(bytes), media_type: "image/bmp",
                         bytes: bytes, title: title, realm: "personal", rendered_at: Time.current)
  end
  Displays.post!(displays: [ desk ], author: agents.fetch("muse"), clearance: "personal", role: "screen", title: "Basalt", priority: "rotate",
                 content: { "markdown" => "Basalt cools fast, so its crystals stay small." }, ttl: 6 * 3600)

  board = SentinelPolicy.create!(principal: agents.fetch("muse"), capability: "display.show", effect: "allow")
  board.set_release!({ "down_to" => "personal", "default" => "personal", "effect" => "review",
                       "guidance" => "Geology, weather and music. Nothing about anyone in the house." }, decider: jenner, rationale: "A board for the desk")
  crossing = { "from" => "intimate", "to" => "personal", "sink" => "desk-screen, a personal screen", "effect" => "review" }
  down = lambda do |ago, title, markdown, **attrs|
    SentinelRequest.create!(principal: agents.fetch("muse"), surface: "sample", realm: "intimate", capability: show, created_at: ago.ago,
                            arguments: { "displays" => %w[desk-screen], "title" => title, "markdown" => markdown }, reason: "Something for the desk", **attrs)
  end
  down.call(7.minutes, "A note", "Thinking about what you said this morning.", decision: "escalate", decided_by: "release", decided_at: 7.minutes.ago,
            rationale: "a person must read it before it goes from intimate to personal (desk-screen, a personal screen): it may allude to a private conversation",
            release: crossing.merge("verdict" => "escalate", "rationale" => "It may allude to a private conversation.", "model" => "sample-large"))
  down.call(3.hours, "Basalt", "Basalt cools fast, so its crystals stay small.", status: "completed", decision: "allow", decided_by: "release",
            decided_at: 3.hours.ago, executed_at: 3.hours.ago, result: { "posts" => [ { "title" => "Basalt" } ] },
            rationale: "released from intimate to personal (desk-screen, a personal screen): a fact about rock",
            release: crossing.merge("verdict" => "approve", "rationale" => "A fact about rock.", "model" => "sample-large"))
  down.call(5.hours, "Tonight", "Something only the two of us would understand.", status: "denied", decision: "deny", decided_by: "release",
            decided_at: 5.hours.ago, rationale: "not released from intimate to personal (desk-screen, a personal screen): addressed to one person, about a private matter",
            release: crossing.merge("verdict" => "deny", "rationale" => "Addressed to one person, about a private matter.", "model" => "sample-large"))

  # The ward: a triaged run, findings in every state, a threat with a proposal
  WardThreatEvent.delete_all
  [ WardThreat, WardFinding, WardRun, WardNote, WardCheck ].each(&:delete_all)
  Principal.find_or_create_by!(name: "ward") { |p| p.kind = "worker"; p.max_clearance = "personal" }
  WardCheck.create!(slug: "exposure", description: "Routes, sign-in gates and open ports")
  ingest = ->(lines, at) { Ward::Ingest.call(check: "exposure", exit_code: 1, lines: lines, finished_at: at, triage: false) }
  standing = [ "FAIL photos: private route photos.example.com resolves publicly", "FAIL grafana: private route grafana.example.com resolves publicly",
               "WARN notepad: review — open notepad; intended public access still needs review.",
               "WARN media-server-with-a-rather-long-resource-name-k3j4h5: private service publishes host ports; verify edge/LAN restrictions" ]
  ingest.call(standing + [ "FAIL old-app: undeclared applications resource (abc123)" ], 20.days.ago)
  run = ingest.call(standing + [ "FAIL renderer: undeclared applications resource (def456)", "FAIL cadance 203.0.113.9:8888: unexpected public TCP port" ], 3.hours.ago)
  run.update!(triage: { "severity" => "attention", "headline" => "Port 8888 is open on cadance; 1 undeclared app",
                        "summary" => "A proxy port that was closed last week now answers from outside. A new app, renderer, is not in the inventory.",
                        "next_steps" => [ "Close 8888 on cadance, or bind it to the tailnet.", "Declare renderer in exposure.yaml if it is yours." ] })
  WardFinding.find_by!(subject: "notepad").acknowledge!(by: jenner, note: "Public on purpose", until_at: 60.days.from_now)
  WardNote.create!(subject: "grafana", body: "Has its own login; moving it to the tailnet is on the list.", author: jenner)
  threat = WardThreat.create!(kind: "cve", title: "Invented remote code execution in PHP", status: "awaiting_upstream", cve_ids: [ "CVE-2026-00000" ],
                              component: "php", assessed_severity: "high", confidence: "verified",
                              affected: [ { "name" => "coolify", "component" => "php", "version" => "8.3.1", "verdict" => "vulnerable", "exposure" => "public" } ])
  threat.update!(proposals: [ { "id" => "sample01", "tier" => 2, "action" => "upgrade", "title" => "Upgrade to v9.9.9", "detail" => "A fixed image is out.",
                                "blast_radius" => "coolify restarts during the upgrade", "state" => "proposed" } ])

  # The Overview: work in hand and failed, what comes next, what it cost, the board
  Mission.where(title: [ "Water the plants", "Sort the photo library", "Price a new boiler" ]).delete_all
  Mission.create!(assignee: agents.fetch("muse"), title: "Water the plants", realm: "household")
  Mission.create!(assignee: agents.fetch("skipsy"), title: "Sort the photo library", realm: "household").update_columns(status: "leased", leased_at: 20.minutes.ago, attempts: 2)
  Mission.create!(assignee: agents.fetch("skipsy"), title: "Price a new boiler", realm: "household").update_columns(status: "failed", error: "Two of three sites wanted a phone number.")
  Schedule.where(name: "morning-brief").delete_all
  Schedule.create!(name: "morning-brief", cron: "0 7 * * *", assignee: agents.fetch("muse"), realm: "household", title: "The morning brief")
  UsageEvent.delete_all
  40.times do |i|
    UsageEvent.create!(role: "chat-default", operation: "chat", surface: i.even? ? "muse" : "kitchen", model: i % 3 == 0 ? "sample-large" : "sample-small", provider: "sample",
                       status: i % 13 == 5 ? "error" : "success", error: ("overloaded" if i % 13 == 5), cost: 0.013 * (i + 1),
                       units: { "input_tokens" => 1800 * (i + 1), "output_tokens" => 90 * (i + 1) }, created_at: (i * 9).hours.ago)
  end
  # A failure today, a call that says what it saw and did, and a forge mission with its session
  UsageEvent.create!(role: "chat-default", operation: "chat", surface: "muse", model: "sample-small", provider: "sample", status: "rate_limited", error: "Too many requests", created_at: 2.hours.ago)
  UsagePayload.where.missing(:usage_event).delete_all
  UsageEvent.record(principal_id: agents.fetch("muse").id, role: "chat-default", operation: "mail.sort", surface: "muse", model: "sample-large", provider: "sample", status: "success", cost: 0.0123, realm: "household",
                    duration_ms: 2300, stop_reason: "tool_use", tool_names: %w[mail.search], ref: "sample/mail", units: { "input_tokens" => 2100, "output_tokens" => 120, "cache_read_tokens" => 900 },
                    payload: { request: { "system" => "You sort the household's mail.", "messages" => [ { "role" => "user", "content" => "Is there anything from the library?" } ], "tools" => [ { "name" => "mail.search" } ] },
                               response: { "content" => "I'll look.", "tool_calls" => [ { "id" => "t1", "name" => "mail.search", "arguments" => { "from" => "library" } } ] } })
  Mission.where("payload->>'kind' LIKE 'forge.%'").where(title: [ "Commission: a tide clock", "Upkeep: hob" ]).destroy_all
  clock = Mission.create!(assignee: agents.fetch("muse"), title: "Commission: a tide clock", realm: "household", payload: { "kind" => "forge.commission", "brief" => "A page that shows the next high tide." })
  clock.update_columns(status: "completed", leased_at: 14.minutes.ago, result: { "summary" => "Built the tide clock and opened a pull request.", "cost" => 1.84, "pull_request" => "https://example.com/pull/1", "tests" => "12 passed" })
  said = ->(*blocks) { { "type" => "assistant", "message" => { "content" => blocks } } }
  session = [ { "type" => "user", "message" => { "content" => "Build a page that shows the next high tide." } }, said.({ "type" => "thinking", "thinking" => "Where do tides come from?" }),
              said.({ "type" => "text", "text" => "I'll look at what is here first." }, { "type" => "tool_use", "id" => "a", "name" => "Bash", "input" => { "command" => "ls app/views" } }),
              { "type" => "user", "message" => { "content" => [ { "type" => "tool_result", "tool_use_id" => "a", "content" => "clock.html\ntide.html" } ] } },
              said.({ "type" => "tool_use", "id" => "b", "name" => "Bash", "input" => { "command" => "bin/test" } }),
              { "type" => "user", "message" => { "content" => [ { "type" => "tool_result", "tool_use_id" => "b", "content" => "1 failed", "is_error" => true } ] } }, { "type" => "mode" } ]
  session += Array.new(120) { |i| said.({ "type" => "text", "text" => "Step #{i + 1}." }) }
  Trajectories.store!(clock, Forge::Trajectory.gzip({ "format" => 1, "sessions" => [ { "session" => "5a3p1e00", "path" => "5a3p1e00.jsonl", "jsonl" => session.map { |l| "#{l.to_json}\n" }.join } ] }.to_json))
  Mission.create!(assignee: agents.fetch("skipsy"), title: "Upkeep: hob", realm: "household", payload: { "kind" => "forge.upkeep" })
  BoardPost.delete_all
  BoardPost.create!(thread_id: "sample", thread_slug: "garden", thread_topic: "The garden", realm: "household", surface: "sample",
                    sender_agent: agents.fetch("muse"), body: "Frost tonight: I have asked skipsy to remind someone to bring the lemons in.")

  # People and records: a loop, a note, a date, and one of everything retracted
  muse_writes = Records::Writer.new(principal: agents.fetch("muse"), surface: "sample")
  RecordVersion.delete_all
  Record.delete_all
  RecordCollection.delete_all
  Records.create_collection({ "name" => "sample-orders", "key" => "order_id", "description" => "What was ordered, and where it is", "realm" => "household",
                              "schema" => { "type" => "object", "required" => %w[order_id], "properties" => { "order_id" => { "type" => "string" } } } }, owner: jenner)
  Records.create_collection({ "name" => "sample-readings", "key" => "day", "description" => "The rain gauge", "realm" => "household" }, owner: jenner)
  3.times { |i| Records.put({ "collection" => "sample-orders", "data" => { "order_id" => "113-#{i}", "item" => "Dishwasher tablets", "total" => 11.5 + i } }, by: muse_writes) }
  Records.put({ "collection" => "sample-readings", "data" => { "day" => "2026-12-20", "mm" => 4 } }, by: muse_writes)
  Records.delete({ "collection" => "sample-orders", "key" => "113-2", "reason" => "A test order" }, by: muse_writes)
  Records.delete_collection({ "collection" => "sample-readings", "reason" => "The gauge broke" }, by: muse_writes)

  [ PeopleLoop, PeopleEvent, PeopleNote, GroupMembership, PersonHandle, PeopleGroup, Person ].each(&:delete_all)
  people_write = People::Writer.new(principal: agents.fetch("muse"), surface: "sample")
  Current.set(clearance: "household") do
    ada = People.create({ "display_name" => "Ada Example", "handles" => [ "+15550001111" ], "circles" => [ "book club" ] }, by: people_write)
    People.create({ "display_name" => "Bo Example", "handles" => [ "+15550002222" ], "circles" => [ "book club" ] }, by: people_write)
    [ 40, 31, 19, 4 ].each { |days| People.record({ "person" => ada.id, "kind" => "reached_out", "direction" => days == 19 ? "outbound" : "inbound", "channel" => "text", "at" => days.days.ago.iso8601, "summary" => "text about the next book" }, by: people_write) }
    People.note({ "person" => ada.id, "body" => "Allergic to walnuts." }, by: people_write)
  end

  puts "sample: #{Petition.count} petitions, #{SentinelRequest.count} requests"

  # The simulator's key: kept across reseeds, minted when the file or its row is gone.
  if (path = ENV["KEY_FILE"]).present?
    held = File.exist?(path) ? File.read(path).strip : nil
    unless ApiKey.authenticate(held)
      token, = ApiKey.rotate!(principal: jenner, surface: "simulator", default_clearance: "intimate")
      File.write(path, token, perm: 0o600)
    end
  end
end
