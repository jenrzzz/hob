require_relative "test_helper"

# The gem's signatures must be exactly what hob's PluginSignature verifies;
# hob's own test suite checks the same vectors from its side.
class PluginTest < Minitest::Test
  KEY = "k" * 64

  def test_a_manifest_signature_is_bound_to_the_installation_revision_nonce_delivery_secret_and_body
    header = Hob::Plugin.sign_manifest(body: "{}", nonce: "n1", revision: 7, key: KEY, installation: "mise", delivery_secret: "s3cret")
    kid = Hob::Plugin.delivery_key_id("s3cret")
    expected = OpenSSL::HMAC.hexdigest("SHA256", KEY, [ "hob-manifest.v1", "mise", 7, "n1", kid, "{}" ].join("\n"))
    assert_equal "rev=7,kid=#{kid},v1=#{expected}", header
    assert_equal 16, kid.length
    assert_equal "", Hob::Plugin.delivery_key_id(nil)
    assert_raises(Hob::Plugin::Error) { Hob::Plugin.sign_manifest(body: "{}", nonce: "n", revision: 1, key: "", installation: "mise") }
    assert_raises(Hob::Plugin::Error) { Hob::Plugin.sign_manifest(body: "{}", nonce: "n", revision: "1", key: KEY, installation: "mise") }
  end

  def test_announce_posts_a_signed_ping
    sent = nil
    transport = lambda do |url, body, headers, _timeout|
      sent = [ url, body, headers ]
      [ "202", '{"queued":true}' ]
    end
    assert Hob::Plugin.announce(url: "https://hob.test/", key: KEY, installation: "mise", transport: transport)

    url, body, headers = sent
    assert_equal "https://hob.test/v1/plugins/announce", url
    assert_equal "mise", headers["X-Hob-Installation"]
    t = headers["X-Hob-Signature"][/\At=(\d+)/, 1]
    expected = OpenSSL::HMAC.hexdigest("SHA256", KEY, [ "hob-announce.v1", "mise", t, body ].join("\n"))
    assert_equal "t=#{t},v1=#{expected}", headers["X-Hob-Signature"]

    refused = ->(*) { [ "401", '{"error":"signature does not verify"}' ] }
    error = assert_raises(Hob::Plugin::Error) { Hob::Plugin.announce(url: "https://hob.test", key: KEY, installation: "mise", transport: refused) }
    assert_match(/401/, error.message)
    assert_raises(Hob::Plugin::Error) { Hob::Plugin.announce(url: nil, key: KEY, installation: "mise") }
  end

  def test_a_message_is_posted_signed_under_its_own_context
    sent = nil
    transport = lambda do |url, body, headers, _timeout|
      sent = [ url, body, headers ]
      [ "201", '{"id":"01A","to":"meluzina","wakes":true}' ]
    end
    receipt = tell(transport)
    assert_equal({ "id" => "01A", "to" => "meluzina", "wakes" => true }, receipt)

    url, body, headers = sent
    assert_equal "https://hob.test/v1/plugins/messages", url
    assert_equal({ "to" => "meluzina", "body" => "3 landed", "ref" => "mirror/3" }, JSON.parse(body))
    t = headers["X-Hob-Signature"][/\At=(\d+)/, 1]
    expected = OpenSSL::HMAC.hexdigest("SHA256", KEY, [ "hob-message.v1", "kat", t, body ].join("\n"))
    assert_equal "t=#{t},v1=#{expected}", headers["X-Hob-Signature"]
  end

  def test_a_message_hob_refuses_is_told_apart_from_one_to_try_again
    refused = assert_raises(Hob::Plugin::Error) { tell(->(*) { [ "403", '{"error":"nobody has let kat"}' ] }) }
    refute_kind_of Hob::Plugin::Unavailable, refused
    assert_match(/nobody has let kat/, refused.message)
    assert_raises(Hob::Plugin::Unavailable) { tell(->(*) { [ "502", "bad gateway" ] }) }
    # A closed port: nothing listens on the discard port here.
    assert_raises(Hob::Plugin::Unavailable) { tell(nil, url: "http://127.0.0.1:9") }
  end

  private

  def tell(transport, url: "https://hob.test/")
    Hob::Plugin.message(to: "meluzina", body: "3 landed", ref: "mirror/3", url: url, key: KEY, installation: "kat", transport: transport)
  end
end
