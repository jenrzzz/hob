require "test_helper"

# What agents made, on the admin pages (ARTIFACTS.md): the list, an
# artifact's review page for each kind, its bytes handed out sandboxed, and
# the remarks, redlines and verdicts a person makes there.
class AdminArtifactsControllerTest < ActionDispatch::IntegrationTest
  PNG = ("\x89PNG\r\n\x1A\n".b + ("\x00".b * 16)).freeze

  setup do
    admin_signing_in!
    Notify.transport = ->(*) { 200 }
    @muse, = agent("muse")
    @writer = Artifacts::Writer.new(principal: @muse, surface: "muse")
  end

  teardown do
    admin_signed_out!
    Notify.transport = nil
  end

  def publish(attrs = {})
    Artifact.find(Artifacts.publish({ "title" => "Q1 plan", "content" => "# Plan\n\nShip the thing in *March*.\n" }.merge(attrs.stringify_keys), by: @writer)["artifact"]["id"])
  end

  test "the pages need a person signed in" do
    artifact = publish
    get "/admin/artifacts"
    assert_redirected_to "/login"
    get "/admin/artifacts/#{artifact.id}/versions/1/raw"
    assert_redirected_to "/login"
    post "/admin/artifacts/#{artifact.id}/remarks", params: { body: "hm" }
    assert_equal 0, ArtifactRemark.count
  end

  test "the list puts what is waiting first and counts open threads" do
    done = publish(title: "Old chart")
    Artifacts.decide({ "artifact" => done.id, "verdict" => "accepted" }, by: Artifacts::Writer.new(principal: @principal, surface: "admin"))
    waiting = publish
    Artifacts.remark({ "artifact" => waiting.id, "body" => "hm" }, by: @writer)
    admin_sign_in
    get "/admin/artifacts"
    assert_response :ok
    assert_equal [ "Q1 plan", "Old chart" ], css_select("table td a").map(&:text)
    assert_select "tr", /Q1 plan.*waiting for review\s+1\s+muse/m
    assert_select "header nav .badge", "1"
  end

  test "a write-up is rendered, scrubbed, and carries its open threads for the page to draw" do
    artifact = publish(content: "# Plan\n\nShip in *March*.\n\n<script>alert(1)</script>\n\n![x](https://example.com/x.png)\n")
    admin_sign_in
    post "/admin/artifacts/#{artifact.id}/remarks",
         params: { body: "", version: 1, redline: "1", suggestion: "April", anchor: { type: "quote", exact: "March", prefix: "Ship in " }.to_json }
    thread = ArtifactRemark.sole
    assert_redirected_to "/admin/artifacts/#{artifact.id}?version=1#thread-#{thread.id}"
    assert_equal [ "April", "March", @principal, "admin" ], [ thread.suggestion, thread.anchor["exact"], thread.author, thread.surface ]

    get "/admin/artifacts/#{artifact.id}"
    assert_response :ok
    assert_select "#doc h1", "Plan"
    assert_select "#doc em", "March"
    assert_select "#doc script", 0
    assert_select "#doc img", 0
    assert_select "#thread-#{thread.id} .redline del", "March"
    assert_select "#thread-#{thread.id} .redline ins", "April"
    data = JSON.parse(css_select("#review-data").first.text)
    assert_equal [ "text", [ thread.id ], "April" ], [ data["kind"], data["threads"].map { |t| t["id"] }, data["threads"].first["suggestion"] ]
  end

  test "a remark the page cannot make is refused with what was wrong" do
    artifact = publish
    admin_sign_in
    post "/admin/artifacts/#{artifact.id}/remarks", params: { body: "" }
    assert_redirected_to "/admin/artifacts/#{artifact.id}"
    assert_match(/needs a body or a suggestion/, flash[:alert])
    post "/admin/artifacts/#{artifact.id}/remarks", params: { body: "x", anchor: "{not json" }
    assert flash[:alert].present?
    assert_equal 0, ArtifactRemark.count
  end

  test "reply, resolve and reopen" do
    artifact = publish
    thread = ArtifactRemark.find(Artifacts.remark({ "artifact" => artifact.id, "body" => "Done in v2." }, by: @writer)["remark"]["id"])
    admin_sign_in
    post "/admin/artifacts/#{artifact.id}/remarks", params: { body: "Thanks.", reply_to: thread.id }
    assert_equal [ "Thanks." ], thread.replies.map(&:body)
    post "/admin/artifacts/#{artifact.id}/remarks/#{thread.id}/resolve"
    assert_equal @principal, thread.reload.resolved_by
    get "/admin/artifacts/#{artifact.id}"
    assert_select "details summary", "Resolved (1)"
    assert_select "#thread-#{thread.id} .who", /muse \(agent\)/
    post "/admin/artifacts/#{artifact.id}/remarks/#{thread.id}/resolve", params: { reopen: 1 }
    assert_not thread.reload.resolved?
  end

  test "a verdict ends the review, and is only offered on the current version" do
    artifact = publish
    Artifacts.publish({ "artifact" => artifact.id, "content" => "# Plan\n\nShip the thing in April.\n", "note" => "April" }, by: @writer)
    admin_sign_in
    get "/admin/artifacts/#{artifact.id}?version=1"
    assert_select "button[name=verdict]", 0
    assert_select "strong", "not the current version"
    get "/admin/artifacts/#{artifact.id}?version=2&diff=1"
    assert_select "pre.diff .del", "Ship the thing in *March*."
    assert_select "pre.diff .add", "Ship the thing in April."

    post "/admin/artifacts/#{artifact.id}/decide", params: { verdict: "changes", body: "May." }
    assert_equal [ "changes", @principal ], artifact.reload.values_at(:status, :decided_by)
    get "/admin/artifacts/#{artifact.id}"
    assert_select ".verdict", /tester\s+asked for changes to v2.*May\./m
    post "/admin/artifacts/#{artifact.id}/decide", params: { verdict: "meh" }
    assert_match(/verdict is one of/, flash[:alert])
  end

  test "a page is shown in a sandboxed frame, and its bytes are served to run scripts and reach nothing" do
    artifact = publish(content: "<h1>Hi</h1><script>fetch('/v1/todos')</script>", media_type: "text/html")
    admin_sign_in
    get "/admin/artifacts/#{artifact.id}"
    assert_select "iframe#page[sandbox='allow-scripts'][src='/admin/artifacts/#{artifact.id}/versions/1/raw?review=1']"

    get "/admin/artifacts/#{artifact.id}/versions/1/raw"
    assert_response :ok
    assert_equal "<h1>Hi</h1><script>fetch('/v1/todos')</script>", response.body
    assert_equal "text/html; charset=utf-8", response.headers["Content-Type"]
    policy = response.headers["Content-Security-Policy"]
    assert_match(/\Asandbox allow-scripts; default-src 'none';/, policy)
    assert_no_match(/allow-same-origin|https?:|connect-src/, policy)
    assert_equal "nosniff", response.headers["X-Content-Type-Options"]

    get "/admin/artifacts/#{artifact.id}/versions/1/raw?review=1"
    assert_includes response.body, 'hob: "selection"'
  end

  test "a picture and a table are shown for pinning, and neither's bytes run anything" do
    image = publish(content: nil, content_base64: Base64.strict_encode64(PNG), filename: "chart.png")
    Artifacts.remark({ "artifact" => image.id, "body" => "axis", "anchor" => { "type" => "region", "x" => 0.1, "y" => 0.1, "w" => 0.2, "h" => 0.2 } }, by: @writer)
    svg = publish(content: "<svg xmlns='http://www.w3.org/2000/svg'><script>alert(1)</script></svg>", media_type: "image/svg+xml")
    data = publish(content: "name,total\nrice,4\n<b>beans</b>,x\n", media_type: "text/csv")
    admin_sign_in

    get "/admin/artifacts/#{image.id}"
    assert_select "#stage img[src='/admin/artifacts/#{image.id}/versions/1/raw']"
    assert_select ".thread .quote", /1\s+·\s+a region of the picture/
    get "/admin/artifacts/#{image.id}/versions/1/raw?download=1"
    assert_equal [ "image/png", PNG ], [ response.headers["Content-Type"], response.body.b ]
    assert_match(/attachment; filename="chart.png"/, response.headers["Content-Disposition"])

    get "/admin/artifacts/#{svg.id}/versions/1/raw"
    assert_match(/\Asandbox; default-src 'none'/, response.headers["Content-Security-Policy"])

    get "/admin/artifacts/#{data.id}"
    assert_select "table.data th[data-col=total]", "total"
    assert_select "table.data td[data-row='2'][data-col=name]", "<b>beans</b>"
    get "/admin/artifacts/#{data.id}/versions/1/raw"
    assert_equal "text/plain; charset=utf-8", response.headers["Content-Type"]
    get "/admin/artifacts/#{data.id}/versions/7/raw"
    assert_response :not_found
  end

  test "taken away, an artifact leaves the list; it is restored, or purged for good" do
    artifact = publish
    admin_sign_in
    post "/admin/artifacts/#{artifact.id}/retract"
    assert artifact.reload.retracted?
    get "/admin/artifacts"
    assert_select "h1", "Taken away"
    post "/admin/artifacts/#{artifact.id}/restore"
    assert_not artifact.reload.retracted?
    post "/admin/artifacts/#{artifact.id}/purge"
    assert_match(/take it away first/, flash[:alert])
    post "/admin/artifacts/#{artifact.id}/retract"
    post "/admin/artifacts/#{artifact.id}/purge"
    assert_equal 0, Artifact.count
  end

  test "an artifact above the person's clearance is not found" do
    artifact = publish(realm: "intimate")
    @principal.update!(max_clearance: "personal")
    admin_sign_in
    get "/admin/artifacts/#{artifact.id}"
    assert_response :not_found
  end
end
