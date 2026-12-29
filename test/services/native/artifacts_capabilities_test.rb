require "test_helper"

# artifacts.* (ARTIFACTS.md): how an agent publishes what it made and reads
# what was said back, and the two things only a person's own tools do.
class ArtifactsCapabilitiesTest < ActiveSupport::TestCase
  READS = %w[artifacts.list artifacts.get artifacts.remarks].freeze
  ACTS = %w[artifacts.publish artifacts.upload artifacts.remark].freeze

  setup do
    native_capabilities!
    Notify.transport = ->(*) { 200 }
    @muse, = agent("muse")
    policy!(@muse, "artifacts.*", "allow")
  end

  teardown { Notify.transport = nil }

  def submit(capability, arguments = {}, agent: @muse, realm: "household", **more)
    arguments = arguments.merge(more)
    as(agent, realm: realm) { Sentinel.submit!(agent: agent, capability: capability, arguments: arguments, reason: "the plan you asked for") }
  end

  def completed(capability, arguments = {}, **more)
    request = submit(capability, arguments, **more)
    assert_equal "completed", request.status, request.error.to_s
    request.result
  end

  test "sync! registers six capabilities at household, closed, with schemas that name what Artifacts takes" do
    caps = Capability.where("name LIKE 'artifacts.%'").index_by(&:name)
    assert_equal (READS + ACTS).sort, caps.keys.sort
    assert_equal READS.sort, caps.values.select { |c| c.kind == "read" }.map(&:name).sort
    caps.each_value do |cap|
      assert_equal "household", cap.realm
      assert_equal false, cap.input_schema["additionalProperties"], cap.name
      assert_not cap.requires_person?, cap.name
      assert cap.description.length > 80, "#{cap.name}: agents read these"
    end
    assert_equal Artifacts::PUBLISH_ATTRIBUTES.sort, caps["artifacts.publish"].input_schema["properties"].keys.sort
    assert_equal Artifacts::UPLOAD_ATTRIBUTES.sort, caps["artifacts.upload"].input_schema["properties"].keys.sort
    assert_equal Artifacts::LIST_FILTERS.sort, caps["artifacts.list"].input_schema["properties"].keys.sort
    assert_equal Artifacts::GET_ATTRIBUTES.sort, caps["artifacts.get"].input_schema["properties"].keys.sort
    assert_equal Artifacts::REMARKS_ATTRIBUTES.sort, caps["artifacts.remarks"].input_schema["properties"].keys.sort
    assert_equal Artifacts::REMARK_ATTRIBUTES.sort, caps["artifacts.remark"].input_schema["properties"].keys.sort
    assert_equal Artifacts::MEDIA.keys, caps["artifacts.publish"].input_schema.dig("properties", "media_type", "enum")
  end

  test "an agent publishes, a person redlines and sends it back, and the agent reads that, revises, and answers" do
    made = completed("artifacts.publish", "title" => "Q1 plan", "content" => "Ship in March.", "note" => "draft")
    id = made["artifact"]["id"]
    assert_equal [ "household", "muse", Artifacts::NOTICE ], [ made["artifact"]["realm"], made["artifact"]["made_by"]["principal"], made["notice"] ]
    version = ArtifactVersion.sole
    assert_equal [ @muse, "muse", SentinelRequest.last.id ], [ version.made_by, version.surface, version.sentinel_request_id ]

    person = Artifacts::Writer.new(principal: @principal, surface: "admin")
    redline = Artifacts.remark({ "artifact" => id, "suggestion" => "April", "anchor" => { "type" => "quote", "exact" => "March" } }, by: person)["remark"]
    Artifacts.decide({ "artifact" => id, "verdict" => "changes" }, by: person)

    assert_equal [ id ], completed("artifacts.list", "status" => "changes", "made_by" => "muse")["artifacts"].map { |a| a["id"] }
    read = completed("artifacts.remarks", "artifact" => id, "open" => true)
    assert_equal [ [ redline["id"], "April", "person" ] ], read["remarks"].map { |r| [ r["id"], r["suggestion"], r["author"]["kind"] ] }
    assert_equal "Ship in March.", completed("artifacts.get", "artifact" => id)["content"]

    revised = completed("artifacts.publish", "artifact" => id, "content" => "Ship in April.", "note" => "April, as redlined")
    assert_equal [ 2, "review" ], revised["artifact"].values_at("version", "status")
    reply = completed("artifacts.remark", "artifact" => id, "reply_to" => redline["id"], "body" => "Done in v2.")["remark"]
    assert_equal [ redline["id"], "agent", 1 ], [ reply["reply_to"], reply["author"]["kind"], reply["version"] ]
    assert_equal SentinelRequest.last.id, ArtifactRemark.find(reply["id"]).sentinel_request_id
  end

  test "an agent asks for an address, and what is checked without the bytes is checked then" do
    asked = completed("artifacts.upload", "title" => "Chart", "filename" => "chart.png", "note" => "first")
    assert_equal [ "image/png", "POST", Artifacts::MAX_BYTES ], [ asked["media_type"], asked["upload"]["method"], asked["upload"]["max_bytes"] ]
    assert_match(%r{\A/v1/artifact_uploads/up_[\w-]{40,}\z}, asked["upload"]["path"])
    upload = ArtifactUpload.sole
    assert_equal [ @muse, "muse", SentinelRequest.last.id, "household" ], [ upload.principal, upload.surface, upload.sentinel_request_id, upload.realm ]
    assert_equal({ "title" => "Chart", "filename" => "chart.png", "note" => "first", "media_type" => "image/png", "realm" => "household" }, upload.attrs)
    assert_not_includes upload.attributes.values.compact.map(&:to_s).join(" "), asked["upload"]["path"].split("/").last
    assert_in_delta ArtifactUpload::TTL.from_now, Time.iso8601(asked["upload"]["expires_at"]), 5
    assert_empty Artifact.all

    assert_match(/media_type is required/, submit("artifacts.upload", "title" => "Chart").error)
    assert_match(/needs a title/, submit("artifacts.upload", "filename" => "chart.png").error)
    assert_match(/above this request's clearance/, submit("artifacts.upload", "title" => "x", "filename" => "a.png", "realm" => "personal").error)
    assert_match(/unknown attribute: content/, submit("artifacts.upload", "title" => "x", "filename" => "a.md", "content" => "y").error)
    plan = completed("artifacts.publish", "title" => "Plan", "content" => "Ship.")["artifact"]["id"]
    assert_match(/a different kind of thing/, submit("artifacts.upload", "artifact" => plan, "filename" => "a.png").error)
    assert_equal [ plan, 1 ], completed("artifacts.upload", "artifact" => plan, "filename" => "plan.md")["artifact"].values_at("id", "version")
  end

  test "a mistake is an answer, and an artifact above the agent's clearance is not there" do
    failed = submit("artifacts.publish", "content" => "no title")
    assert_equal "failed", failed.status
    assert_match(/Invalid: a new artifact needs a title/, failed.error)
    assert_match(/above this request's clearance/, submit("artifacts.publish", "title" => "x", "content" => "y", "realm" => "personal").error)

    secret = Artifacts.publish({ "title" => "Private", "content" => "x", "realm" => "personal" }, by: Artifacts::Writer.new(principal: @principal, surface: "t"))
    assert_match(/NotFound: no artifact/, submit("artifacts.get", "artifact" => secret["artifact"]["id"]).error)
    assert_empty completed("artifacts.list")["artifacts"]
  end

  test "a person's assistant has the same tools, and the two only a person has" do
    tools = Mcp.tools("household")
    assert_equal %w[artifacts_decide artifacts_get artifacts_list artifacts_publish artifacts_remark artifacts_remarks artifacts_resolve artifacts_upload],
                 tools.keys.grep(/\Aartifacts_/).sort
    assert tools["artifacts_list"].as_json.dig("annotations", "readOnlyHint")

    Current.clearance = "household"
    made = Mcp.call("artifacts_publish", "title" => "Chart", "content" => "a,b\n1,2\n", "filename" => "rows.csv")
    id = made["artifact"]["id"]
    assert_equal [ "data", "tester", "household" ], made["artifact"].values_at("kind", "for", "realm")
    thread = Mcp.call("artifacts_remark", "artifact" => id, "body" => "odd", "anchor" => { "type" => "cell", "row" => 1, "column" => "b" })["remark"]
    assert_equal true, Mcp.call("artifacts_resolve", "artifact" => id, "remark" => thread["id"])["remark"]["resolved"]
    assert_equal false, Mcp.call("artifacts_resolve", "artifact" => id, "remark" => thread["id"], "resolved" => false)["remark"]["resolved"]
    assert_equal "accepted", Mcp.call("artifacts_decide", "artifact" => id, "verdict" => "accepted")["artifact"]["status"]
    assert_raises(Artifacts::Invalid) { Mcp.call("artifacts_decide", "artifact" => id, "verdict" => "meh") }
  end
end
