require "test_helper"

# cast.segment.submit: a guest on a cast hands over its own recorded
# segment through the sentinel (Casts::Segments does the work). ffprobe is
# stood in for, so the bytes need only look like an mp3.
class CastSegmentSubmitTest < ActiveSupport::TestCase
  MP3 = ("ID3\x04\x00\x00\x00\x00\x00\x00" + "x" * 200).b.freeze
  REASON = "Skipsy's weather segment for tomorrow's briefing".freeze

  setup do
    native_capabilities!
    @cast = cast!(guests: [ { "key" => "skip", "name" => "Skipsy", "principal" => "skipsy", "max_seconds" => 90 } ])
    @skipsy, = agent("skipsy", clearance: "intimate")
    policy!(@skipsy, "cast.segment.submit", "allow")
    @probe = Casts::Mixer.method(:probe)
    Casts::Mixer.define_singleton_method(:probe) { |_path| 31.25 }
  end

  teardown do
    Casts::Mixer.define_singleton_method(:probe, @probe)
  end

  def submit(arguments = {}, agent: @skipsy, realm: "personal")
    arguments = { "cast" => "briefing", "audio_base64" => Base64.strict_encode64(MP3),
                  "transcript" => "Rain by noon, then not.", "edition" => "2026-12-15" }.merge(arguments)
    as(agent, realm: realm) { Sentinel.submit!(agent: agent, capability: "cast.segment.submit", arguments: arguments, reason: REASON) }
  end

  test "a guest's segment is kept for the edition, and the request row keeps its digest, not its bytes" do
    request = submit({ "headline" => "Weather" })
    assert_equal "completed", request.status, request.error.to_s
    sha = Digest::SHA256.hexdigest(MP3)
    assert_equal({ "cast" => "briefing", "edition" => "2026-12-15", "guest" => "skip", "seconds" => 31.25,
                   "bytes" => MP3.bytesize, "sha256" => sha, "episode" => "pending",
                   "notice" => Sentinel::Native::CastSegmentSubmit::NOTICE }, request.result)

    segment = Casts::Segments.for(@cast, "2026-12-15").sole
    assert_equal [ "skipsy", "Weather", MP3 ], [ segment.principal, segment.headline, segment.clip.bytes ]

    stored = request.reload.arguments
    assert_equal "#{MP3.bytesize} bytes, sha256:#{sha}, not kept here", stored["audio_base64"]
    refute_includes request.attributes.to_json, Base64.strict_encode64(MP3)
    assert_equal "Rain by noon, then not.", stored["transcript"]
  end

  test "one sent after the edition's episode was made says so" do
    @cast.episodes.create!(edition: "2026-12-15", title: "Tuesday", realm: "personal", status: "ready")
    request = submit
    assert_equal "completed", request.status, request.error.to_s
    assert_equal "already made", request.result["episode"]
  end

  test "malformed base64 is refused, and the row keeps none of it" do
    request = submit({ "audio_base64" => "not-base64!!!" })
    assert_equal "failed", request.status
    assert_match(/audio_base64 is not valid base64/, request.error)
    assert_equal "not kept here", request.reload.arguments["audio_base64"]
  end

  test "an agent the cast does not name as a guest is refused" do
    marley, = agent("marley", clearance: "personal")
    policy!(marley, "cast.segment.submit", "allow")
    request = submit({}, agent: marley)
    assert_equal "failed", request.status
    assert_match(/marley is not a guest on briefing/, request.error)
    assert_equal 0, CastSegment.count
  end

  test "bytes that are not an mp3 are refused" do
    request = submit({ "audio_base64" => Base64.strict_encode64("RIFF....WAVEfmt " + "x" * 40) })
    assert_equal "failed", request.status
    assert_match(/not an mp3/, request.error)
  end

  test "a request at a clearance above the cast's realm puts nothing in it" do
    request = submit({}, realm: "intimate")
    assert_equal "failed", request.status
    assert_match(/personal show, and this request is at intimate/, request.error)
    assert_equal 0, CastSegment.count
  end

  test "a cast the request cannot see, an unknown argument, and a missing transcript are refused" do
    assert_match(/no cast "nope"/, submit({ "cast" => "nope" }).error)
    assert_match(/unknown argument bogus/, submit({ "bogus" => 1 }).error)
    assert_match(/needs a transcript/, submit({ "transcript" => "" }).error)
    hidden = submit({}, realm: "household")
    assert_match(/no cast "briefing"/, hidden.error, "a personal cast is not there at household")
  end

  test "capability: act, household tier, closed schema, a tool wherever capabilities are" do
    cap = Capability.find_by!(name: "cast.segment.submit")
    assert cap.native?
    assert_equal [ "act", "household", false ], [ cap.kind, cap.realm, cap.input_schema["additionalProperties"] ]
    assert_equal %w[audio_base64 cast transcript], cap.input_schema["required"].sort
    assert_includes Mcp.tools("household").keys, "cast_segment_submit"
  end
end
