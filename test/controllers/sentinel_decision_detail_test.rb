require "test_helper"

# What a person's phone gets beside a request or a petition so it can be
# decided there (SENTINEL.md; clients/ios), and the history as one list.
class SentinelDecisionDetailTest < ActionDispatch::IntegrationTest
  setup do
    native_capabilities!
    @muse, @agent_token = agent("muse", clearance: "personal")
    Notify.transport = ->(*) { }
  end

  teardown { Notify.transport = nil }

  def submit(capability, arguments)
    policy!(@muse, capability, "confirm") unless SentinelPolicy.exists?(principal: @muse, capability: capability)
    as(@muse, realm: "personal") { Sentinel.submit!(agent: @muse, capability: capability, arguments: arguments, reason: "because") }
  end

  def facts = body.dig("context", "facts").to_h { |f| [ f["label"], f["value"] ] }
  def agent_auth = { "Authorization" => "Bearer #{@agent_token}" }

  def mail(*attachments)
    submit("hob.mail.send_files", { "to" => [ "a@example.com" ], "subject" => "Claim", "body" => "Attached.", "attachments" => attachments })
  end

  test "a mail's files are listed, and only what a phone draws has bytes to fetch" do
    jpeg = ("\xFF\xD8\xFF\xE0img" + "x" * 40).b
    request = mail({ "filename" => "damage.jpg", "mime_type" => "image/jpeg", "content_base64" => Base64.strict_encode64(jpeg) },
                   { "filename" => "page.html", "mime_type" => "text/html", "content_base64" => Base64.strict_encode64("<script>") },
                   { "filename" => "notes.txt", "mime_type" => "text/plain", "content_base64" => Base64.strict_encode64("line one") },
                   { "filename" => "bad.jpg", "mime_type" => "image/jpeg", "content_base64" => "!!" })

    get "/v1/sentinel/requests/#{request.id}", headers: auth
    assert_response :ok
    assert_equal [ "a@example.com", "Claim" ], facts.values_at("To", "Subject")
    files = body.dig("context", "files")
    assert_equal %w[image none text none], files.pluck("preview")
    assert_equal [ jpeg.bytesize, Digest::SHA256.hexdigest(jpeg) ], files.first.values_at("size", "sha256")
    assert_equal "line one", files.third["excerpt"]
    assert_match(/invalid base64/, files.last["note"])

    get "/v1/sentinel/requests/#{request.id}/media/0", headers: auth
    assert_response :ok
    assert_equal [ "image/jpeg", jpeg ], [ response.media_type, response.body.b ]
    assert_equal "nosniff", response.headers["X-Content-Type-Options"]
    [ 1, 2, 3, 9 ].each do |index|
      get "/v1/sentinel/requests/#{request.id}/media/#{index}", headers: auth
      assert_response :not_found, "file #{index}"
    end
  end

  test "a held image shows by digest, and one that is gone is a warning" do
    png = ("\x89PNG" + "x" * 40).b
    blob = Clearance.with("personal") { Blob.store!(bytes: png, media_type: "image/png", realm: "personal") }
    held = mail({ "digest" => blob.digest })
    get "/v1/sentinel/requests/#{held.id}/media/0", headers: auth
    assert_equal png, response.body.b

    gone = mail({ "digest" => "sha256:#{'0' * 64}" })
    get "/v1/sentinel/requests/#{gone.id}", headers: auth
    assert_match(/the send will fail/, body.dig("context", "warning"))
  end

  test "a cast segment comes with its words and its audio" do
    mp3 = ("ID3" + "x" * 40).b
    capability = Capability.find_or_create_by!(name: "cast.segment.submit") { |c| c.assign_attributes(description: "x", kind: "act", realm: "household", venue: "poll", config: { "assignee" => "muse" }) }
    request = Clearance.with("personal") do
      SentinelRequest.create!(principal: @muse, capability: capability, surface: "muse", realm: "personal", status: "pending",
                              arguments: { "cast" => "morning", "headline" => "Rain", "transcript" => "It rains.", "audio_base64" => Base64.strict_encode64(mp3) })
    end
    get "/v1/sentinel/requests/#{request.id}", headers: auth
    assert_equal [ "morning", "today", "Rain" ], facts.values_at("Cast", "Edition", "Headline")
    assert_equal "audio", body.dig("context", "files", 0, "preview")
    get "/v1/sentinel/requests/#{request.id}/media/0", headers: auth
    assert_equal [ "audio/mpeg", mp3 ], [ response.media_type, response.body.b ]
  end

  test "a records change shows what it would take, while it is still to decide" do
    collection = RecordCollection.create!(name: "orders", description: "Every order", key_path: "id", realm: "household", principal: @principal, proposed_by: @muse)
    request = submit("records.collection.delete", { "collection" => collection.name, "reason" => "old" })
    get "/v1/sentinel/requests/#{request.id}", headers: auth
    assert_equal "orders and all 0 records in it", facts["Would retract"]

    post "/v1/sentinel/requests/#{request.id}/decide", params: { decision: "deny" }, headers: auth, as: :json
    assert_response :ok
    assert_equal "denied", body["status"]
    assert_not body.key?("context")

    missing = submit("records.delete", { "collection" => "nope", "key" => "1", "reason" => "x" })
    get "/v1/sentinel/requests/#{missing.id}", headers: auth
    assert_match(/would fail/, body.dig("context", "warning"))
  end

  test "a merge names both people" do
    keep = Person.create!(display_name: "Ada", realm: "household")
    fold = Person.create!(display_name: "Ada L", realm: "household")
    request = submit("people.merge", { "into" => "person:#{keep.id}", "from" => "person:#{fold.id}", "reason" => "same" })
    get "/v1/sentinel/requests/#{request.id}", headers: auth
    assert_match(/\AAda \(household; no handles/, facts["Keep"])
    assert_match(/\AAda L \(/, facts["Fold in"])
  end

  test "a request carries its grant, claim, cost and the agent's other asks" do
    first = submit("hob.usage", { "since" => "2026-09-01" })
    request = submit("hob.usage", { "since" => "2026-10-01" })
    Clearance.with("personal") { AuthorizationClaim.create!(principal: @muse, sentinel_request: request, status: "spot_checked", quote: "yes do it", realm: "personal") }
    UsageEvent.create!(role: "sentinel-reviewer", operation: "sentinel.review", ref: request.ref, model: "m", provider: "p", status: "success", cost: 0.01, units: {}, surface: "muse")

    get "/v1/sentinel/requests/#{request.id}", headers: auth
    assert_equal "confirm", body.dig("grant", "effect")
    assert_equal({ "quote" => "yes do it", "status" => "spot_checked", "spot_checked" => true }, body["claim"])
    assert_equal({ "calls" => 1, "cost" => 0.01, "ref" => request.ref }, body["usage"])
    assert_equal [ first.id ], body["related"].pluck("id")

    post "/v1/sentinel/requests/#{request.id}/decide", params: { decision: "deny", fabricated: true }, headers: auth, as: :json
    assert_equal "fabricated", body.dig("claim", "status")
    assert @muse.reload.capabilities_frozen?
  end

  test "an agent sees none of it, nor the history" do
    request = submit("hob.usage", { "since" => "2026-09-01" })
    get "/v1/sentinel/requests/#{request.id}", headers: agent_auth
    assert_response :ok
    assert_empty body.keys & %w[context grant claim usage related surface]
    get "/v1/sentinel/requests/#{request.id}/media/0", headers: agent_auth
    assert_response :forbidden
    get "/v1/sentinel/history", headers: agent_auth
    assert_response :forbidden
  end

  test "a petition says what the agent already holds and what deciding cost" do
    policy!(@muse, "hob.usage", "review", guidance: "its own spend", constraints: { "since" => { "max" => 10 } })
    petition = Clearance.with("personal") do
      Petition.create!(principal: @muse, surface: "muse", realm: "personal", want: "more", capability_name: "hob.usage")
    end
    get "/v1/sentinel/petitions/#{petition.id}", headers: auth
    assert_equal [ "review", "its own spend", "since at most 10" ], body["held"].values_at("effect", "guidance", "bounds")
    assert_equal 0, body.dig("usage", "calls")
    get "/v1/sentinel/petitions/#{petition.id}", headers: agent_auth
    assert_empty body.keys & %w[held usage surface]
  end

  test "the history pages through both kinds and filters" do
    base = Time.utc(2026, 11, 1, 12)
    usage = Capability.find_by!(name: "hob.usage")
    Clearance.with("personal") do
      Array.new(Sentinel::History::PAGE + 2) do |i|
        SentinelRequest.create!(principal: @muse, capability: usage, arguments: {}, surface: "muse", realm: "personal", status: "completed", created_at: base + i.minutes)
      end
      Petition.create!(principal: @muse, surface: "muse", realm: "personal", want: "w" * 400, status: "denied", created_at: base - 1.day)
    end
    get "/v1/sentinel/history", headers: auth
    assert_response :ok
    seen = body["items"].pluck("id")
    assert_equal Sentinel::History::PAGE, seen.size
    assert_includes body["agents"], "muse"

    get "/v1/sentinel/history", params: { before: body["next"] }, headers: auth
    assert_equal %w[request request petition], body["items"].pluck("kind")
    assert_empty seen & body["items"].pluck("id")
    assert_not body.key?("next")
    assert_equal 300, body["items"].last["about"].size

    get "/v1/sentinel/history", params: { status: "denied", kind: "petitions" }, headers: auth
    assert_equal 1, body["items"].size
    get "/v1/sentinel/history", params: { agent: "nobody" }, headers: auth
    assert_empty body["items"]
  end
end
