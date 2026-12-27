require "test_helper"

# A picture one of her tools showed her, for the door to pass on
# (V1::PicturesController, PictureCopy).
class PicturesTest < ActionDispatch::IntegrationTest
  setup do
    @convo = conversation(realm: "intimate")
  end

  # A real picture made by vips; noise, so a big one is big in bytes too.
  def picture(width, height, suffix = ".png", comment: nil)
    Dir.mktmpdir do |dir|
      vips = ->(*args) { system("vips", *args, exception: true) }
      vips.("gaussnoise", "#{dir}/n.v", width.to_s, height.to_s, "--mean", "128", "--sigma", "60")
      vips.("cast", "#{dir}/n.v", "#{dir}/u.v", "uchar")
      vips.("bandjoin", "#{dir}/u.v #{dir}/u.v #{dir}/u.v", "#{dir}/out#{suffix}")
      bytes = File.binread("#{dir}/out#{suffix}")
      # A JPEG comment segment, straight after the start of image.
      bytes = bytes.byteslice(0, 2) + "\xFF\xFE".b + [ comment.bytesize + 2 ].pack("n") + comment.b + bytes.byteslice(2..) if comment
      bytes
    end
  end

  # A node carrying the picture, as a tool's answer unless said otherwise. -> its digest
  def shown(bytes, convo: @convo, media_type: "image/png", kind: "tool_result", venue: "native")
    blob = Blob.store!(bytes: bytes, media_type: media_type, realm: convo.realm)
    branch = convo.branch
    node = MessageNode.append!(
      conversation: convo, parent_hash: branch.head_hash, role: "user", kind: kind, content: "{}",
      attachments: [ { "type" => "image", "media_type" => media_type, "digest" => blob.digest, "size" => bytes.bytesize } ],
      meta: { "tool" => "kat_mirror", "tool_call_id" => "c1", "venue" => venue }.compact
    )
    branch.advance!(node)
    blob.digest
  end

  def fetch(digest, convo: @convo, headers: auth)
    get "/v1/conversations/#{convo.id}/pictures/#{digest}", headers: headers
  end

  def size_of(bytes)
    Tempfile.create("size", binmode: true) do |f|
      f.write(bytes)
      f.flush
      Gateway::ModelImage.dimensions(f.path)
    end
  end

  test "a picture a capability showed her in a turn is handed to the door by its digest" do
    native_capabilities!
    her, = agent("meluzina", clearance: "personal")
    mel = persona("mel")
    mel.update!(tools: { "agent" => "meluzina" })
    policy!(her, "shell.*", "allow")
    shell_host("meluzina-box", agent: her)
    png = picture(300, 200)
    Shells::Backends::Fake.machine("meluzina-box").files["me.png"] = png
    @fake.call_tools([ { id: "v1", name: "shell_view_image", arguments: { path: "me.png" } } ])
    @fake.reply("look at that")
    ChatTurn.new(conversation: @convo, branch: @convo.branch, persona: mel, content: "show me").call
    digest = Blob.digest_of(png)
    assert_includes @fake.calls.last.messages.to_s, "[image #{digest}]", "she can name it"

    fetch(digest)
    assert_response :ok
    assert_equal [ digest, "image/jpeg" ], body.values_at("digest", "media_type")
    sent = Base64.strict_decode64(body["data"])
    assert_equal [ 300, 200 ], size_of(sent)
    assert_equal body["size"], sent.bytesize
    assert_equal "no-store", response.headers["Cache-Control"]
  ensure
    Shells::Backends::Fake.reset!
  end

  test "what goes out carries no metadata, and is small enough to send" do
    fetch(shown(picture(300, 200, ".jpg", comment: "studio/1234 secret prompt"), media_type: "image/jpeg"))
    refute_includes Base64.strict_decode64(body["data"]), "secret prompt".b

    big = picture(3000, 3000)
    assert_operator big.bytesize, :>, PictureCopy::MAX_BYTES
    fetch(shown(big))
    assert_response :ok
    sent = Base64.strict_decode64(body["data"])
    assert_operator sent.bytesize, :<=, PictureCopy::MAX_BYTES
    assert_operator size_of(sent).max, :<, 3000
  end

  test "something that is not a picture is refused, whatever it is labelled" do
    fetch(shown("<svg xmlns='http://www.w3.org/2000/svg'/>"))
    assert_response :unprocessable_entity
    assert_match(/not a picture/, body["error"])

    fetch(shown("\x89PNG\r\n\x1A\n#{'x' * 64}".b))
    assert_response :unprocessable_entity
    assert_match(/could not be read/, body["error"])
  end

  test "only a picture a tool of hers showed, and only in this conversation" do
    elsewhere = shown(picture(20, 20), convo: conversation(realm: "intimate"))
    his = shown(picture(21, 20), kind: "text", venue: nil)
    from_a_client = shown(picture(22, 20), venue: "client")
    [ elsewhere, his, from_a_client, "sha256:#{'0' * 64}", "sha256:abc", "https:%2F%2Fexample%2Fa", "..%2F..%2Fetc%2Fpasswd" ].each do |digest|
      fetch(digest)
      assert_response :not_found, digest
      refute_includes response.body, %("data")
    end
  end

  test "another surface, an agent, and a key cleared below it get nothing" do
    digest = shown(picture(20, 20))
    other = ApiKey.issue!(principal: @principal, surface: "kat", default_clearance: "intimate")
    fetch(digest, headers: { "Authorization" => "Bearer #{other}" })
    assert_response :not_found

    _, theirs = agent("muse", clearance: "intimate")
    fetch(digest, headers: { "Authorization" => "Bearer #{theirs}" })
    assert_response :forbidden

    fetch(digest, headers: auth("X-Hob-Clearance" => "personal"))
    assert_response :not_found
  end
end
