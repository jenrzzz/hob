require "test_helper"

# /v1/artifact_uploads/:token (ARTIFACTS.md): where a file goes after
# artifacts.upload said it may. No key: the token is good for one publish,
# of what was asked for, as whoever asked, at the clearance they asked at.
class ArtifactUploadsControllerTest < ActionDispatch::IntegrationTest
  PNG = ("\x89PNG\r\n\x1A\n".b + ("\x00".b * 16)).freeze
  OCTETS = { "Content-Type" => "application/octet-stream" }.freeze

  setup do
    Notify.transport = ->(*) { 200 }
    @muse, = agent("muse")
  end

  teardown { Notify.transport = nil }

  def address(attrs, by: @muse, realm: "household", request_id: nil)
    writer = Artifacts::Writer.new(principal: by, surface: by.name, request_id: request_id)
    asked = Clearance.with(realm) { Current.set(clearance: realm) { Artifacts.upload(attrs, by: writer) } }
    asked["upload"]["path"]
  end

  test "the file goes up with no key, once, as the agent that asked" do
    path = address({ "title" => "Chart", "filename" => "chart.png", "note" => "first" }, request_id: "req_1")
    post path, params: PNG, headers: OCTETS
    assert_response :created
    assert_equal [ "Chart", "image", "household", "muse" ], [ *body["artifact"].values_at("title", "kind", "realm"), body["artifact"]["made_by"]["principal"] ]
    version = ArtifactVersion.sole
    assert_equal [ PNG, @muse, "muse", "req_1", "first" ], [ version.bytes, version.made_by, version.surface, version.sentinel_request_id, version.note ]
    upload = ArtifactUpload.sole
    assert_equal body["artifact"]["id"], upload.artifact_id
    assert upload.used_at

    post path, params: PNG + "\x00".b, headers: OCTETS
    assert_response :not_found
    assert_match(/was used/, body["error"])
    assert_equal 1, ArtifactVersion.count
  end

  test "the next version goes up the same way, by PUT too" do
    id = Artifacts.publish({ "title" => "Chart", "filename" => "chart.png", "realm" => "household" },
                           by: Artifacts::Writer.new(principal: @muse, surface: "muse"), bytes: PNG)["artifact"]["id"]
    put address({ "artifact" => id, "filename" => "chart.png", "note" => "bigger" }), params: PNG + "\x00".b, headers: OCTETS
    assert_response :created
    assert_equal [ id, 2 ], body["artifact"].values_at("id", "version")
  end

  test "an upload hob turns down leaves the address good; one that has run out, or was never given, is not there" do
    path = address({ "title" => "Chart", "filename" => "chart.png" })
    post path, params: "not a picture", headers: OCTETS
    assert_response :unprocessable_entity
    assert_match(/not image\/png/, body["error"])
    post path, params: "", headers: OCTETS
    assert_match(/empty/, body["error"])
    post path, params: PNG, headers: OCTETS
    assert_response :created

    late = address({ "title" => "Late", "filename" => "late.png" })
    travel ArtifactUpload::TTL + 1.second do
      post late, params: PNG, headers: OCTETS
      assert_response :not_found
    end
    post "/v1/artifact_uploads/up_#{'x' * 43}", params: PNG, headers: OCTETS
    assert_response :not_found
    assert_equal 1, Artifact.count
  end

  test "it publishes at the clearance it was asked at, whatever that is, and no higher" do
    post address({ "title" => "Mine", "filename" => "mine.png" }, by: @principal, realm: "personal"), params: PNG, headers: OCTETS
    assert_response :created
    assert_equal [ "personal", "tester" ], body["artifact"].values_at("realm", "for")

    secret = Artifacts.publish({ "title" => "Private", "filename" => "p.png", "realm" => "personal" },
                               by: Artifacts::Writer.new(principal: @principal, surface: "t"), bytes: PNG)["artifact"]["id"]
    path = address({ "title" => "x", "filename" => "x.png" })
    ArtifactUpload.order(:created_at).last.update_columns(attrs: { "artifact" => secret, "media_type" => "image/png" })
    post path, params: PNG + "\x00".b, headers: OCTETS
    assert_response :not_found
    assert_equal 1, Artifact.find(secret).version
  end
end
