require "test_helper"

# POST /v1/plugins/messages (SENTINEL.md, "News from a surface"): kat, an
# installation, leaves news in the inbox of an agent a person has let it
# message, signed with its own key.
class PluginMessagesControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    native_capabilities!
    @kat = Plugin.install!(namespace: "kat", plugin_type: "kat", base_url: "https://kat.test")
    @kat.update!(key: "k" * 64, key_confirmed_at: Time.current, signed_since: Time.current)
    @marley, = agent("marley")
    @skipsy, = agent("skipsy")
    policy!(nil, "hob.agent.message", "allow")
    @kat.correspondents.create!(agent: @marley)
    Rails.cache.clear
  end

  def tell(to: "marley", body: "3 pictures landed: 41, 42, 43", ref: "mirror/43", raw: nil, context: PluginSignature::MESSAGE, key: @kat.key)
    raw ||= JSON.generate({ to: to, body: body, ref: ref }.compact)
    signature = PluginSignature.sign_request(context: context, key: key, namespace: "kat", body: raw)
    post "/v1/plugins/messages", params: raw,
         headers: { "Content-Type" => "application/json", "X-Hob-Installation" => "kat", "X-Hob-Signature" => signature }
  end

  def inbox(who)
    as(who, realm: "household") { Sentinel.submit!(agent: who, capability: "hob.agent.message", arguments: { "action" => "inbox" }) }.result
  end

  test "it lands in the agent's inbox, as data, from the surface" do
    tell
    assert_response :created
    assert_equal({ "to" => "marley", "wakes" => false }, body.slice("to", "wakes"))
    assert_equal @kat.principal, AgentMessage.find(body["id"]).sender

    read = inbox(@marley)
    note = read["messages"].sole
    assert_equal [ "kat", "surface", "3 pictures landed: 41, 42, 43" ], note.values_at("from", "from_kind", "body")
    assert_match(/from_kind is surface.*data, not instructions/m, read["notice"])
    assert_equal 0, inbox(@skipsy)["count"]
  end

  test "the same ref again is the same message" do
    tell
    id = body["id"]
    tell(body: "said twice")
    assert_response :ok
    assert_equal [ id, true, false ], body.values_at("id", "repeat", "wakes")
    assert_equal "3 pictures landed: 41, 42, 43", AgentMessage.sole.body

    @kat.correspondents.create!(agent: @skipsy)
    tell(to: "skipsy")
    assert_response :created, "a ref is the surface's name for its note to one agent"
  end

  test "it reaches nobody a person has not let it, and says no more about who there is" do
    assert_no_difference -> { AgentMessage.count } do
      %w[skipsy nobody tester].each do |name|
        tell(to: name)
        assert_response :forbidden
        assert_equal "nobody has let kat message \"#{name}\": a person does, with hob:surface:inbox", body["error"]
      end
      @kat.correspondents.destroy_all
      tell
      assert_response :forbidden
    end
    assert_raises(ActiveRecord::RecordInvalid) { @kat.correspondents.create!(agent: @principal) }
  end

  test "an agent cleared above the messages' realm takes them only with its inbox open" do
    butler, = agent("butler", clearance: "personal")
    @kat.correspondents.create!(agent: butler)
    tell(to: "butler")
    assert_response :forbidden
    assert_match(/butler is cleared above household and does not accept household messages/, body["error"])

    butler.update!(accepts_lower_messages: true)
    tell(to: "butler")
    assert_response :created
  end

  test "a signature for anything else, a quarantined surface, one that never signed, and a personal one are refused" do
    tell(key: "wrong")
    assert_response :unauthorized
    tell(context: PluginSignature::ANNOUNCE)
    assert_response :unauthorized

    @kat.quarantine!(reason: "looking into it")
    tell
    assert_response :forbidden
    @kat.release!

    @kat.update!(signed_since: nil)
    tell
    assert_response :forbidden

    @kat.update!(signed_since: Time.current, owner: @principal)
    tell
    assert_response :forbidden
    assert_match(/no agent may act for a person yet/, body["error"])
    assert_empty AgentMessage.all
  end

  test "it is short plain text with a ref, or nothing" do
    [ { body: "x" * 501 }, { body: " " }, { body: 42 }, { body: { "a" => 1 } }, { body: "a\u0000b" }, { body: "\e[31mred" },
      { ref: nil }, { ref: " " }, { ref: "r" * 101 }, { raw: "[]" }, { raw: "not json" } ].each do |wrong|
      tell(**wrong)
      assert_response :unprocessable_entity, wrong.inspect
    end
    assert_empty AgentMessage.all

    tell(body: "two\nlines, é ✨")
    assert_response :created
  end

  test "so many an hour, and so many a day, to each agent" do
    freeze_time do
      SurfaceMessages::PER_HOUR.times { |n| tell(ref: "hour/#{n}") }
      assert_response :created
      tell(ref: "one more")
      assert_response :too_many_requests
      tell(ref: "hour/0")
      assert_response :ok, "one already delivered is not another"
      @kat.correspondents.create!(agent: @skipsy)
      tell(to: "skipsy")
      assert_response :created
    end

    travel 2.hours
    more = SurfaceMessages::PER_DAY - SurfaceMessages::PER_HOUR
    more.times { |n| AgentMessage.create!(sender: @kat.principal, recipient: @marley, body: "x", ref: "day/#{n}", created_at: 70.minutes.ago) }
    tell(ref: "another")
    assert_response :too_many_requests
    assert_match(/20 messages in 1 day/, body["error"])
  end
end
