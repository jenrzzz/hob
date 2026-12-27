require "test_helper"

# Artifacts (ARTIFACTS.md): what an agent made for a person to look at,
# every version of it, and what was said back.
class ArtifactsTest < ActiveSupport::TestCase
  PNG = ("\x89PNG\r\n\x1A\n".b + ("\x00".b * 16)).freeze
  PLAN = "# Plan\n\nShip the thing in March.\n".freeze

  setup do
    @muse, = agent("muse")
    @writer = Artifacts::Writer.new(principal: @muse, surface: "muse")
    @person = Artifacts::Writer.new(principal: @principal, surface: "admin")
    @pings = []
    Notify.transport = ->(url, title, body, _headers) { @pings << [ url, title, body ] and 200 }
    ENV["HOB_NOTIFY_URL"] = "http://ntfy.test/hob"
    ENV["HOB_CLIENT_URL"] = "https://hob.test/"
  end

  teardown do
    Notify.transport = nil
    ENV.delete("HOB_NOTIFY_URL")
    ENV.delete("HOB_CLIENT_URL")
  end

  def publish(attrs = {}, by: @writer, **more)
    Artifacts.publish({ "title" => "Q1 plan", "content" => PLAN }.merge(attrs).merge(more.stringify_keys), by: by)
  end

  def invalid(pattern, &block)
    assert_match pattern, assert_raises(Artifacts::Invalid, &block).message
  end

  test "an agent publishes a write-up: version 1, in review, and a person is told where to read it" do
    made = publish(note: "first draft", links: [ "mission:01ABC" ])
    artifact, version = made.values_at("artifact", "version")
    assert made["changed"]
    assert_equal [ "Q1 plan", "text", 1, "review", "intimate", "https://hob.test/admin/artifacts/#{artifact['id']}" ],
                 artifact.values_at("title", "kind", "version", "status", "realm", "url")
    assert_equal({ "principal" => "muse", "surface" => "muse" }, artifact["made_by"])
    assert_equal [ 1, "text/markdown", PLAN.bytesize, "first draft" ], version.values_at("version", "media_type", "size", "note")
    assert_nil artifact["for"], "an agent's artifact is for whoever looks unless it says"

    assert_equal 1, @pings.size
    assert_match(/muse made “Q1 plan”/, @pings.first[1])
    assert_match(%r{first draft\nhttps://hob.test/admin/artifacts/}, @pings.first[2])
  end

  test "what a person's own assistant publishes is theirs to review, and nobody is pinged" do
    made = publish(by: @person)
    assert_equal "tester", made["artifact"]["for"]
    assert_empty @pings
  end

  test "the kind follows the media type, which the filename can say" do
    assert_equal "page", publish(content: "<h1>hi</h1>", media_type: "text/html; charset=utf-8")["artifact"]["kind"]
    assert_equal "data", publish(content: "a,b\n1,2\n", filename: "rows.csv")["artifact"]["kind"]
    image = publish(content: nil, content_base64: Base64.strict_encode64(PNG), filename: "chart.png")
    assert_equal [ "image", "image/png" ], [ image["artifact"]["kind"], image["version"]["media_type"] ]

    invalid(/not image\/png/) { publish(content: nil, content_base64: Base64.strict_encode64("GIF89a"), media_type: "image/png") }
    invalid(/one of them/) { publish(content_base64: "aGk=") }
    invalid(/one of them/) { publish(content: nil) }
    invalid(/not base64/) { publish(content: nil, content_base64: "not base64!", media_type: "image/png") }
    invalid(/media_type is required/) { publish(content: nil, content_base64: "aGk=") }
    invalid(/is not kept/) { publish(media_type: "application/pdf") }
    invalid(/must be UTF-8 text/) { publish(content: nil, content_base64: Base64.strict_encode64("\xFF\xFE".b), media_type: "text/plain") }
    invalid(/not a path/) { publish(filename: "../plan.md") }
    invalid(/needs a title/) { publish(title: nil) }
    invalid(/unknown attribute: colour/) { publish(colour: "red") }
    invalid(/is not a ref/) { publish(links: [ "https://example.com" ]) }
    invalid(/not a person/) { publish(for: "muse") }
  end

  test "a new version goes back to review; the same bytes again are nothing; a different kind is refused" do
    id = publish["artifact"]["id"]
    Artifacts.decide({ "artifact" => id, "verdict" => "changes", "body" => "April, not March" }, by: @person)
    assert_equal "changes", Artifact.find(id).status

    again = publish(artifact: id, title: nil, content: PLAN.sub("March", "April"), note: "moved to April")
    assert_equal [ 2, "review", true ], [ again["artifact"]["version"], again["artifact"]["status"], again["changed"] ]
    assert_nil again["artifact"]["decided_by"]
    assert_match(/revised \(v2\)/, @pings.last[1])

    same = publish(artifact: id, title: nil, content: PLAN.sub("March", "April"))
    assert_equal [ 2, false ], [ same["artifact"]["version"], same["changed"] ]
    assert_equal 2, ArtifactVersion.count

    invalid(/a different kind of thing is a new artifact/) { publish(artifact: id, content: "<p>hi</p>", media_type: "text/html") }
    assert_raises(Artifacts::NotFound) { publish(artifact: "nope") }
    assert_equal PLAN, Artifacts.get("artifact" => id, "version" => 1)["content"]
    assert_equal [ 1, 2 ], Artifacts.get("artifact" => "artifact:#{id}", "content" => false)["versions"].map { |v| v["version"] }
  end

  test "an artifact is kept at the caller's realm, never above it, and is not found below it" do
    clearance!("household")
    invalid(/above this request's clearance/) { publish(realm: "personal") }
    clearance!("intimate")
    id = publish(realm: "personal")["artifact"]["id"]

    clearance!("household")
    assert_raises(Artifacts::NotFound) { Artifacts.get("artifact" => id) }
    assert_empty Artifacts.list["artifacts"]
    assert_equal 0, ArtifactVersion.count
  end

  test "remarks: a comment on a quote, a redline, a reply, and the cursor an agent reads from" do
    id = publish["artifact"]["id"]
    comment = Artifacts.remark({ "artifact" => id, "body" => "Which thing?",
                                 "anchor" => { "type" => "quote", "exact" => "the thing", "prefix" => "x" * 300 } }, by: @person)["remark"]
    assert_equal 200, comment["anchor"]["prefix"].length
    assert_equal({ "principal" => "tester", "kind" => "person", "surface" => "admin" }, comment["author"])
    redline = Artifacts.remark({ "artifact" => id, "suggestion" => "April",
                                 "anchor" => { "type" => "quote", "exact" => "March" } }, by: @person)["remark"]
    assert_equal [ "April", false, 1 ], redline.values_at("suggestion", "resolved", "version")

    read = Artifacts.remarks("artifact" => id)
    assert_equal [ comment["id"], redline["id"] ], read["remarks"].map { |r| r["id"] }
    assert_equal 2, Artifacts.list["artifacts"].first["open_remarks"]

    reply = Artifacts.remark({ "artifact" => id, "reply_to" => comment["id"], "body" => "The importer." }, by: @writer)["remark"]
    assert_equal [ comment["id"], "agent" ], [ reply["reply_to"], reply["author"]["kind"] ]
    nested = Artifacts.remark({ "artifact" => id, "reply_to" => reply["id"], "body" => "Say so." }, by: @person)["remark"]
    assert_equal comment["id"], nested["reply_to"], "a reply to a reply is under the thread's first remark"

    newer = Artifacts.remarks("artifact" => id, "since" => read["next_since"])
    assert_equal [ reply["id"], nested["id"] ], newer["remarks"].map { |r| r["id"] }
    assert_equal newer["next_since"], Artifacts.remarks("artifact" => id, "since" => newer["next_since"])["next_since"]

    Artifacts.resolve({ "artifact" => id, "remark" => reply["id"] }, by: @person)
    assert_equal [ redline["id"] ], Artifacts.remarks("artifact" => id, "open" => true)["remarks"].map { |r| r["id"] }
    Artifacts.resolve({ "artifact" => id, "remark" => comment["id"] }, by: @person, resolved: false)
    assert_equal 4, Artifacts.remarks("artifact" => id, "open" => true)["remarks"].size

    invalid(/only a person may resolve/) { Artifacts.resolve({ "artifact" => id, "remark" => comment["id"] }, by: @writer) }
    invalid(/needs a body or a suggestion/) { Artifacts.remark({ "artifact" => id }, by: @person) }
    invalid(/takes no anchor/) { Artifacts.remark({ "artifact" => id, "reply_to" => comment["id"], "body" => "x", "suggestion" => "y" }, by: @person) }
    invalid(/give a quote anchor/) { Artifacts.remark({ "artifact" => id, "suggestion" => "April" }, by: @person) }
    invalid(/anchored by quote, not region/) do
      Artifacts.remark({ "artifact" => id, "body" => "x", "anchor" => { "type" => "region", "x" => 0, "y" => 0, "w" => 1, "h" => 1 } }, by: @person)
    end
    invalid(/needs `exact`/) { Artifacts.remark({ "artifact" => id, "body" => "x", "anchor" => { "type" => "quote" } }, by: @person) }
    invalid(/since is a cursor/) { Artifacts.remarks("artifact" => id, "since" => "yesterday") }
    assert_raises(Artifacts::NotFound) { Artifacts.remark({ "artifact" => id, "reply_to" => "nope", "body" => "x" }, by: @person) }
    assert_raises(Artifacts::NotFound) { Artifacts.remark({ "artifact" => id, "body" => "x", "version" => 9 }, by: @person) }
  end

  test "a picture takes a region and a table a cell" do
    image = publish(content: nil, content_base64: Base64.strict_encode64(PNG), media_type: "image/png")["artifact"]["id"]
    region = Artifacts.remark({ "artifact" => image, "body" => "axis label",
                                "anchor" => { "type" => "region", "x" => 0.1, "y" => 0.25, "w" => 0.5, "h" => 0.123456 } }, by: @person)
    assert_equal({ "type" => "region", "x" => 0.1, "y" => 0.25, "w" => 0.5, "h" => 0.1235 }, region["remark"]["anchor"])
    invalid(/fractions from 0 to 1/) do
      Artifacts.remark({ "artifact" => image, "body" => "x", "anchor" => { "type" => "region", "x" => 0.8, "y" => 0, "w" => 0.5, "h" => 1 } }, by: @person)
    end
    assert_not Artifacts.get("artifact" => image).key?("content"), "a picture's bytes are not handed back"

    data = publish(content: "name,total\nrice,4\nbeans,x\n", media_type: "text/csv")["artifact"]["id"]
    cell = Artifacts.remark({ "artifact" => data, "body" => "not a number", "anchor" => { "type" => "cell", "row" => 2, "column" => "total" } }, by: @person)
    assert_equal({ "type" => "cell", "row" => 2, "column" => "total" }, cell["remark"]["anchor"])
    invalid(/a row, a column, or both/) { Artifacts.remark({ "artifact" => data, "body" => "x", "anchor" => { "type" => "cell" } }, by: @person) }
    invalid(/it has no colour/) { Artifacts.remark({ "artifact" => data, "body" => "x", "anchor" => { "type" => "cell", "row" => 1, "colour" => "red" } }, by: @person) }
  end

  test "a verdict is a person's, is a remark in the thread, and reaches the maker's channel" do
    @muse.update!(channel: "http://ntfy.test/muse")
    id = publish["artifact"]["id"]
    invalid(/only a person may give a verdict/) { Artifacts.decide({ "artifact" => id, "verdict" => "accepted" }, by: @writer) }
    invalid(/verdict is one of/) { Artifacts.decide({ "artifact" => id, "verdict" => "meh" }, by: @person) }

    decided = Artifacts.decide({ "artifact" => id, "verdict" => "accepted", "body" => "Good." }, by: @person)
    assert_equal [ "accepted", "tester" ], decided["artifact"].values_at("status", "decided_by")
    assert_equal [ "accepted", "Good.", true ], decided["remark"].values_at("verdict", "body", "resolved")
    assert_equal [ "http://ntfy.test/muse", "hob: tester accepted “Q1 plan”" ], @pings.last.first(2)
    assert_equal 0, Artifacts.list("status" => "accepted")["artifacts"].first["open_remarks"]
  end

  test "taken away, an artifact is not found; it comes back whole, or is purged for good" do
    id = publish["artifact"]["id"]
    Artifacts.remark({ "artifact" => id, "body" => "hm" }, by: @person)
    artifact = Artifact.find(id)
    invalid(/only a person/) { Artifacts.retract!(artifact, by: @writer) }
    invalid(/take it away first/) { Artifacts.purge!(artifact) }

    Artifacts.retract!(artifact, by: @person)
    assert_raises(Artifacts::NotFound) { Artifacts.get("artifact" => id) }
    assert_empty Artifacts.list["artifacts"]
    Artifacts.restore!(artifact)
    assert_equal 1, Artifacts.get("artifact" => id)["open_remarks"]

    Artifacts.retract!(artifact, by: @person)
    Artifacts.purge!(artifact)
    assert_equal [ 0, 0, 0 ], [ Artifact.count, ArtifactVersion.count, ArtifactRemark.count ]
  end

  test "a table is read from CSV, TSV, JSON and NDJSON, and anything else is left as text" do
    read = ->(content, type) { Artifacts::Table.read(ArtifactVersion.new(bytes: content.b, media_type: type), limit: 2) }
    csv = read.call("name,total\n\"rice, long\",4\nbeans,5\nlentils,6\n", "text/csv")
    assert_equal [ %w[name total], [ [ "rice, long", "4" ], %w[beans 5] ], 3, true ], [ csv.columns, csv.rows, csv.total, csv.truncated? ]
    assert_equal [ %w[a b], [ %w[1 2] ] ], read.call("a\tb\n1\t2\n", "text/tab-separated-values").then { |t| [ t.columns, t.rows ] }
    json = read.call('[{"a":1,"b":{"c":2}},{"a":3,"d":[4]}]', "application/json")
    assert_equal [ %w[a b d], [ [ 1, '{"c":2}', nil ], [ 3, nil, "[4]" ] ] ], [ json.columns, json.rows ]
    assert_equal [ [ 1 ], [ 2 ] ], read.call("{\"a\":1}\n\n{\"a\":2}\n", "application/x-ndjson").rows
    assert_nil read.call('{"not":"a list"}', "application/json")
    assert_nil read.call("{nope", "application/json")
    assert_nil read.call("a,\"b\n", "text/csv")
  end

  test "a diff says which lines went and which came" do
    assert_equal [ [ :same, "a" ], [ :del, "b" ], [ :add, "B" ], [ :add, "x" ], [ :same, "c" ] ], Artifacts::Diff.lines("a\nb\nc\n", "a\nB\nx\nc\n")
    assert_equal [ [ :add, "a" ] ], Artifacts::Diff.lines("", "a")
    assert_equal [ [ :same, "a" ] ], Artifacts::Diff.lines("a", "a")
    long = (1..(Artifacts::Diff::LIMIT + 1)).map { |i| "old #{i}" }.join("\n")
    assert_nil Artifacts::Diff.lines(long, "new")
  end
end
