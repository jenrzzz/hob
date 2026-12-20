require "test_helper"

# Stakes (INTENTIONS.md, "The stake"): a broken week's money is owed, waits
# out its grace, and is paid at a donation form by an agent that never sees
# the card.
class StakesTest < ActiveSupport::TestCase
  CARD = { "number" => "4242424242424242", "exp_month" => 7, "exp_year" => 2029, "cvc" => "314", "zip" => "97201", "name" => "T Ester" }.freeze
  FORM = "https://secure.badpac.test/donate".freeze
  NOTHING = { "queued" => [], "burning" => [], "burned" => [], "defaulted" => [] }.freeze
  BURN_KEY = "0x4c0883a69102937d6231471b5dbb6204fe5129617082792ae468d01a3f362318".freeze
  WALLET = "0x2c7536E3605D9C16a7a3D7b1898e529396a65c23".freeze

  # Base, as far as a burn asks of it.
  class FakeChain
    attr_accessor :chain_id, :usdc, :eth, :mined, :pending, :status, :down
    attr_reader :sent

    def initialize
      @chain_id = 8453
      @usdc = 500 * 10**6
      @eth = 10**15
      @mined = 3        # the wallet's nonce in the latest block
      @pending = 3
      @status = nil     # the receipt's status once a sent transaction lands
      @sent = []
      @receipts = {}
    end

    def land!(status = "0x1")
      tx = Evm.hex(Evm::Keccak.digest(Evm.bytes(@sent.last)))
      @receipts[tx] = { "transactionHash" => tx, "status" => status }
      @mined += 1
    end

    def call(method, *params)
      raise Evm::Error, "#{method}: Errno::ECONNREFUSED reaching the node" if down

      case method
      when "eth_chainId" then Evm.quantity(chain_id)
      when "eth_call"
        selector = params.first[:data][2, 8]
        Evm.quantity({ "313ce567" => 6, "70a08231" => usdc }.fetch(selector))
      when "eth_getBalance" then Evm.quantity(eth)
      when "eth_getTransactionCount" then Evm.quantity(params.last == "pending" ? pending : mined)
      when "eth_estimateGas" then Evm.quantity(52_000)
      when "eth_maxPriorityFeePerGas" then Evm.quantity(1_000_000)
      when "eth_getBlockByNumber" then { "baseFeePerGas" => Evm.quantity(5_000_000) }
      when "eth_getTransactionReceipt" then @receipts[params.first]
      when "eth_sendRawTransaction"
        raise Evm::Rpc::RpcError.new(-32000, "already known") if @sent.include?(params.first)

        @sent << params.first
        @pending += 1
        Evm.hex(Evm::Keccak.digest(Evm.bytes(params.first)))
      else raise "the fake chain does not know #{method}"
      end
    end

    def integer(method, *params) = Integer(call(method, *params), 16)

    def read(to, data) = Integer(call("eth_call", { to: to, data: Evm.hex(data) }, "latest"), 16)
  end

  setup do
    travel_to Time.utc(2026, 12, 16, 12)                   # Wednesday; the week of Monday 2026-12-14
    native_capabilities!
    ENV["HOB_STAKE_CARD"] = CARD.to_json
    ENV["HOB_STAKE_WEEKLY_CAP"] = "120"
    ENV["HOB_STAKE_CONTRIBUTOR"] = { "first_name" => "T", "last_name" => "Ester", "employer" => "Self" }.to_json
    @skipsy, = agent("skipsy", clearance: "personal")
    @marley, = agent("marley")
    [ @principal, @skipsy, @marley ].each { |p| p.update!(channel: "https://ntfy.example/#{p.name}") }
    @sent = []
    Notify.transport = ->(url, title, body, *) { @sent << [ url.split("/").last, title, body ]; "200" }
    Intentions.watch!(judge: @skipsy)

    recipient("badpac", FORM, domains: %w[pay.processor.test])
    recipient("worsepac", "https://worsepac.test/give")
    browser("mini")
    @site = Browse::Backends::Fake.site("mini")
    @site.page(FORM, title: "Give to Bad PAC", text: "Chip in", links: { "e9" => "https://secure.badpac.test/thanks" }, fields: %w[e1 e2 e3])
    @site.page("https://secure.badpac.test/thanks", title: "Thank you", text: "Confirmation BP-7781: $50.00 to Bad PAC")
    @site.page("https://elsewhere.test/", title: "Elsewhere", fields: %w[e1])
  end

  teardown do
    Notify.transport = nil
    Browse::Backends::Fake.reset!
    Intentions::Burn.node = nil
    %w[HOB_STAKE_CARD HOB_STAKE_WEEKLY_CAP HOB_STAKE_CONTRIBUTOR HOB_STAKE_BURN_KEY].each { |key| ENV.delete(key) }
  end

  def recipient(name, url, **more)
    Intentions::Stakes.recipient_set({ "name" => name, "title" => name.titleize, "url" => url, "realm" => "household" }.merge(more.stringify_keys), by: @principal)
  end

  def intention(**more)
    Intentions.set({ "name" => "kat-hours", "title" => "Less KAT", "direction" => "at_most", "threshold" => 10, "unit" => "hours",
                     "measure" => "Hours of KAT sittings", "stake" => 50, "witnesses" => %w[skipsy marley], "arbiter" => "marley",
                     "forfeit_to" => %w[badpac worsepac], "starts_on" => "2026-12-14", "realm" => "household" }.merge(more.stringify_keys),
                   by: @principal)
  end

  # A broken verdict for the week of the 14th, judged Monday the 21st at 9.
  def broken(value = 12, **more)
    intention(**more) unless Intention.exists?
    travel_to Time.utc(2026, 12, 21, 9)
    Intentions.verdict({ "intention" => "kat-hours", "value" => value, "evidence" => "kat.activity, summed" }, by: @skipsy)
    IntentionVerdict.order(:created_at).last
  end

  def stakes = Intentions::Stakes

  def pay(verdict, &block)
    as(@skipsy, realm: "personal", &block)
  end

  test "a recipient is a person's to add, keeps what it is, and can be disabled" do
    assert_equal %w[secure.badpac.test pay.processor.test], StakeRecipient.find_by!(name: "badpac").domains
    assert_match(/not a person/, assert_raises(Intentions::Invalid) { stakes.recipient_set({ "name" => "x", "title" => "X", "url" => FORM }, by: @skipsy) }.message)
    assert_match(/Url cannot be changed/, assert_raises(Intentions::Invalid) { recipient("badpac", "https://nicecharity.test/") }.message)
    assert_match(/https URL/, assert_raises(Intentions::Invalid) { recipient("plain", "http://plain.test/") }.message)
    assert_equal false, stakes.recipient_set({ "name" => "worsepac", "enabled" => false }, by: @principal)["recipient"]["enabled"]
    assert_equal [ %w[badpac worsepac], true ], [ stakes.recipients["recipients"].map { |r| r["name"] }, stakes.recipients["armed"] ]
    assert_match(/worsepac is disabled/, assert_raises(Intentions::Invalid) { intention }.message)
  end

  test "naming recipients arms a stake at once; changing them or gaining an arbiter waits" do
    intention(forfeit_to: [], arbiter: nil)
    change = ->(attrs) { Intentions.set(attrs.merge("name" => "kat-hours"), by: @principal) }
    armed = change.("forfeit_to" => %w[badpac])
    assert_equal [ { "forfeit_to" => "2026-12-14" }, %w[badpac] ], [ armed["in_force"], armed["intention"]["forfeit_to"] ]
    assert_equal "2026-12-28", change.("forfeit_to" => %w[badpac worsepac])["in_force"]["forfeit_to"]
    assert_equal "2026-12-28", change.("arbiter" => "marley")["in_force"]["arbiter"]
    assert_match(/own arbiter/, assert_raises(Intentions::Invalid) { change.("arbiter" => "tester") }.message)
    assert_match(/no stake recipient nicecharity/, assert_raises(Intentions::Invalid) { change.("forfeit_to" => %w[nicecharity]) }.message)
  end

  test "a broken week is owed for a day before it can be paid; unarmed or with nowhere to go it is only logged" do
    verdict = broken
    assert_equal [ "owed", Time.utc(2026, 12, 22, 9) ], [ verdict.stake_state, verdict.stake_due_at ]
    assert_match(/50 USD is owed, and is paid after Tuesday 09:00 unless marley waives it/, @sent.find { |s| s[0] == "tester" }[2])
    assert_equal %w[marley tester], @sent.map(&:first).sort
    assert_equal(NOTHING, stakes.sweep!)
    assert_match(/not due until/, assert_raises(Intentions::Invalid) { stakes.start({ "verdict" => verdict.id }, by: @skipsy) }.message)

    Intention.sole.verdicts.delete_all
    ENV.delete("HOB_STAKE_CARD")
    assert_equal "logged", broken.stake_state
  end

  test "the person disputes in the grace, the arbiter rules; a waiver ends it and nothing is paid" do
    verdict = broken
    assert_match(/only tester can dispute/, assert_raises(Intentions::Invalid) { stakes.dispute({ "verdict" => verdict.id, "reason" => "x" }, by: @skipsy) }.message)
    @sent.clear
    disputed = stakes.dispute({ "verdict" => verdict.id, "reason" => "Tuesday was the kids' movie." }, by: @principal)["verdict"]
    assert_equal [ "2026-12-24T09:00:00Z", "Tuesday was the kids' movie." ], disputed.values_at("stake_due_at", "dispute")
    assert_equal [ "marley" ], @sent.map(&:first)
    assert_match(/already disputed/, assert_raises(Intentions::Invalid) { stakes.dispute({ "verdict" => verdict.id, "reason" => "again" }, by: @principal) }.message)
    assert_match(/skipsy is not the arbiter/, assert_raises(Intentions::Invalid) { stakes.rule({ "verdict" => verdict.id, "ruling" => "waive", "reason" => "ok" }, by: @skipsy) }.message)

    travel_to Time.utc(2026, 12, 22, 10)                   # past the first grace, inside the dispute
    assert_empty stakes.sweep!["queued"]
    waived = stakes.rule({ "verdict" => verdict.id, "ruling" => "waive", "reason" => "Tessa says it was the kids." }, by: @marley)["verdict"]
    assert_equal [ "waived", "waived", "marley" ], [ waived["stake_state"], *waived["ruling"].values_at("ruling", "by") ]
    travel_to Time.utc(2026, 12, 30, 9)
    assert_equal(NOTHING, stakes.sweep!)
    assert_match(/nothing is owed/, assert_raises(Intentions::Invalid) { stakes.rule({ "verdict" => verdict.id, "ruling" => "uphold", "reason" => "x" }, by: @marley) }.message)
  end

  test "a dispute after the grace is too late, one upheld is payable at once, and one nobody rules on is paid anyway" do
    verdict = broken
    stakes.dispute({ "verdict" => verdict.id, "reason" => "Miscounted." }, by: @principal)
    stakes.rule({ "verdict" => verdict.id, "ruling" => "uphold", "reason" => "Tessa says it stands." }, by: @marley)
    assert_equal [ verdict.id ], stakes.sweep!["queued"]

    Intention.sole.verdicts.delete_all
    Mission.delete_all
    late = broken
    travel_to Time.utc(2026, 12, 22, 9, 1)
    assert_match(/the grace ended/, assert_raises(Intentions::Invalid) { stakes.dispute({ "verdict" => late.id, "reason" => "x" }, by: @principal) }.message)

    late.update!(disputed_at: Time.utc(2026, 12, 21, 10), stake_due_at: late.created_at + 72.hours)
    assert_empty stakes.sweep!["queued"]
    travel_to Time.utc(2026, 12, 24, 9, 1)
    assert_equal [ late.id ], stakes.sweep!["queued"]
  end

  test "when it falls due the payer gets one mission, and hob types a card the payer never sees" do
    verdict = broken
    travel_to Time.utc(2026, 12, 22, 9, 5)
    assert_equal [ verdict.id ], stakes.sweep!["queued"]
    mission = Mission.sole
    assert_equal [ @skipsy, { "kind" => "stake", "verdict" => verdict.id, "intention" => "kat-hours" } ], [ mission.assignee, mission.payload ]
    assert_empty stakes.sweep!["queued"], "one mission at a time"

    pay(verdict) do
      assert_match(/marley does not pay stakes; skipsy does/, assert_raises(Intentions::Invalid) { stakes.start({ "verdict" => verdict.id }, by: @marley) }.message)
      plan = stakes.start({ "verdict" => verdict.id }, by: @skipsy)
      assert_equal [ 50.0, "badpac", %w[secure.badpac.test pay.processor.test], "Self" ],
                   [ plan["amount"], plan.dig("recipient", "name"), plan.dig("recipient", "domains"), plan.dig("contributor", "employer") ]
      assert_equal %w[card_number card_expiry card_exp_month card_exp_year card_cvc card_zip card_name], plan["card_fields"]
      refute_includes plan.to_json, "4242"

      wide = Browse.open(goal: "Pay the stake", url: FORM)["session"]["id"]
      error = assert_raises(Intentions::Invalid) { stakes.fill({ "verdict" => verdict.id, "session" => wide, "ref" => "e1", "field" => "card_number" }, by: @skipsy) }
      assert_match(/open the session with domains/, error.message)

      session = Browse.open(goal: "Pay the stake", url: FORM, domains: plan.dig("recipient", "domains"))["session"]["id"]
      assert_match(/field is one of/, assert_raises(Intentions::Invalid) { stakes.fill({ "verdict" => verdict.id, "session" => session, "ref" => "e1", "field" => "ssn" }, by: @skipsy) }.message)
      filled = stakes.fill({ "verdict" => verdict.id, "session" => session, "ref" => "e1", "field" => "card_number" }, by: @skipsy)
      assert_equal [ "card_number", "badpac" ], filled.values_at("filled", "recipient")
      stakes.fill({ "verdict" => verdict.id, "session" => session, "ref" => "e2", "field" => "card_expiry" }, by: @skipsy)
      stakes.fill({ "verdict" => verdict.id, "session" => session, "ref" => "e3", "field" => "card_cvc" }, by: @skipsy)
      typed = @site.calls.select { |call| call[0] == :act }.map { |call| call[2].values_at("ref", "text") }
      assert_equal [ %w[e1 4242424242424242], %w[e2 07/29], %w[e3 314] ], typed

      row = BrowseSession.find(session)
      assert_equal [ "stake:#{verdict.id}", %w[card_number card_expiry card_cvc] ], [ row.purpose, row.secret_fields ]
      assert_match(/no screenshots/, assert_raises(Browse::Invalid) { Browse.state(session, screenshot: true) }.message)
      assert_match(/no screenshots/, assert_raises(Browse::Invalid) { Browse.act(session, "action" => "read", "screenshot" => true) }.message)

      done = Browse.act(session, "action" => "click", "ref" => "e9")
      assert_match(/Confirmation BP-7781/, done["snapshot"])
      paid = stakes.settle({ "verdict" => verdict.id, "outcome" => "paid", "recipient" => "badpac", "receipt" => "Confirmation BP-7781: $50.00 to Bad PAC" }, by: @skipsy)["verdict"]
      assert_equal [ "paid", "badpac", "Confirmation BP-7781: $50.00 to Bad PAC" ], paid.values_at("stake_state", "paid_to", "receipt")
      assert_equal %w[open closed], [ BrowseSession.find(wide).status, BrowseSession.find(session).status ], "the tab the card went into is shut"
    end
    assert_equal %w[marley tester], @sent.select { |s| s[1] == "hob: stake paid" }.map(&:first).sort
    assert_match(/nothing is owed/, assert_raises(Intentions::Invalid) { stakes.settle({ "verdict" => verdict.id, "outcome" => "paid", "recipient" => "badpac", "receipt" => "again" }, by: @skipsy) }.message)
  end

  test "whatever the page shows of the card is taken out, however it is spaced" do
    verdict = broken
    travel_to Time.utc(2026, 12, 22, 9, 5)
    pay(verdict) do
      session = Browse.open(goal: "Pay", url: FORM, domains: %w[secure.badpac.test pay.processor.test])["session"]["id"]
      stakes.fill({ "verdict" => verdict.id, "session" => session, "ref" => "e1", "field" => "card_number" }, by: @skipsy)
      stakes.fill({ "verdict" => verdict.id, "session" => session, "ref" => "e3", "field" => "card_cvc" }, by: @skipsy)
      @site.page(FORM, title: "Give 4242 4242 4242 4242", text: "Card 4242-4242-4242-4242 cvc 314, order 13140 for $314.00x", fields: %w[e1])

      page = Browse.act(session, "action" => "read")
      [ page["snapshot"], page["text"], page.dig("session", "title") ].each { |text| refute_match(/4242/, text) }
      assert_equal "Card [hidden] cvc [hidden], order 13140 for $[hidden].00x", page["text"]

      @site.page(FORM, title: "Give", links: { "e9" => "https://secure.badpac.test/find?q=4242424242424242" }, fields: %w[e1])
      gone = Browse.act(session, "action" => "click", "ref" => "e9")      # a form that submits by GET puts it in the address
      assert_equal [ "https://secure.badpac.test/find?q=[hidden]" ] * 2, [ gone.dig("session", "url"), BrowseSession.find(session).url ]

      ENV["HOB_STAKE_CARD"] = CARD.except("cvc").to_json    # the secret is gone: nothing can be taken out, so nothing is shown
      assert_match(/\A\[hidden\]: this page holds something/, Browse.state(session)["snapshot"])
    end
  end

  test "the card is typed only on the recipient's own form, in the payer's own session" do
    verdict = broken
    travel_to Time.utc(2026, 12, 22, 9, 5)
    elsewhere = pay(verdict) { Browse.open(goal: "Pay", url: "https://elsewhere.test/", domains: %w[elsewhere.test])["session"]["id"] }
    error = pay(verdict) { assert_raises(Intentions::Invalid) { stakes.fill({ "verdict" => verdict.id, "session" => elsewhere, "ref" => "e1", "field" => "card_number" }, by: @skipsy) } }
    assert_match(/only on a recipient's own form; this tab is at https:\/\/elsewhere.test/, error.message)
    assert_empty @site.calls.select { |call| call[0] == :act }

    mine = Browse.open(goal: "Look", url: FORM, domains: %w[secure.badpac.test])["session"]["id"]      # the person's tab, not the payer's
    assert_raises(Browse::NotFound) { pay(verdict) { stakes.fill({ "verdict" => verdict.id, "session" => mine, "ref" => "e1", "field" => "card_number" }, by: @skipsy) } }
  end

  test "a failed form is tried again later at the next recipient, inside the weekly cap, until it defaults" do
    verdict = broken
    travel_to Time.utc(2026, 12, 22, 9, 5)
    stakes.sweep!
    failed = pay(verdict) { stakes.settle({ "verdict" => verdict.id, "outcome" => "failed", "recipient" => "badpac", "receipt" => "A captcha." }, by: @skipsy) }["verdict"]
    assert_equal [ "owed", 1 ], failed.values_at("stake_state", "failed_attempts")
    Mission.sole.update!(status: "completed")
    assert_empty stakes.sweep!["queued"], "not again within six hours"

    travel_to Time.utc(2026, 12, 22, 16)
    ENV.delete("HOB_STAKE_CARD") # the jobs app, where the sweep runs, holds no card
    assert_equal [ verdict.id ], stakes.sweep!["queued"]
    ENV["HOB_STAKE_CARD"] = CARD.to_json
    assert_equal "worsepac", pay(verdict) { stakes.start({ "verdict" => verdict.id }, by: @skipsy) }.dig("recipient", "name")

    ENV["HOB_STAKE_WEEKLY_CAP"] = "40"
    assert_match(/would pass the weekly cap of 40/, pay(verdict) { assert_raises(Intentions::Invalid) { stakes.start({ "verdict" => verdict.id }, by: @skipsy) } }.message)

    @sent.clear
    travel_to Time.utc(2026, 12, 25, 9, 1)
    assert_equal(NOTHING.merge("defaulted" => [ verdict.id ]), stakes.sweep!)
    assert_equal [ "defaulted", "cancelled" ], [ verdict.reload.stake_state, Mission.order(:created_at).last.status ]
    assert_equal %w[marley skipsy tester], @sent.map(&:first).sort
    assert_match(/Collect it by hand/, @sent.first[2])
  end

  # The latest notice of a stake's turn, to anyone.
  def told(what)
    @sent.reverse.find { |_, title, _| title == "hob: stake #{what}" }&.last
  end

  # A stake whose forms all failed, at the deadline.
  def forms_ran_out(chain = FakeChain.new)
    ENV["HOB_STAKE_BURN_KEY"] = BURN_KEY
    Intentions::Burn.node = chain
    verdict = broken
    travel_to Time.utc(2026, 12, 22, 9, 5)
    stakes.sweep!
    pay(verdict) { stakes.settle({ "verdict" => verdict.id, "outcome" => "failed", "recipient" => "badpac", "receipt" => "A captcha." }, by: @skipsy) }
    Mission.where(status: "queued").update_all(status: "completed")
    @sent.clear
    travel_to Time.utc(2026, 12, 25, 9, 1)
    verdict
  end

  test "a stake no form would take is burned: written down, sent once, and settled when it lands" do
    chain = FakeChain.new
    verdict = forms_ran_out(chain)

    assert_equal NOTHING.merge("burning" => [ verdict.id ]), stakes.sweep!
    verdict.reload
    assert_equal [ "burning", "burn", 3, WALLET, 50_000_000 ], [ verdict.stake_state, verdict.stake_recipient, *verdict.stake_receipt.values_at("nonce", "from", "units") ]
    assert_equal [ verdict.stake_receipt["raw"] ], chain.sent
    assert_equal verdict.stake_receipt["tx"], Evm.hex(Evm::Keccak.digest(Evm.bytes(chain.sent.sole)))
    assert_includes chain.sent.sole, "a9059cbb#{'0' * 24}000000000000000000000000000000000000dead#{(50_000_000).to_s(16).rjust(64, '0')}"
    assert_equal %w[marley skipsy tester], @sent.map(&:first).sort
    assert_match(%r{hob is burning it: 50 USDC to an address nobody can spend from. https://basescan.org/tx/0x\h{64}}, told("burning"))
    assert_equal "burning", verdict.as_json["stake_state"]

    @sent.clear
    travel 15.minutes
    assert_equal NOTHING, stakes.sweep!, "not landed yet: it is sent again as it was, never re-signed"
    assert_equal 1, chain.sent.size

    chain.land!
    travel 15.minutes
    assert_equal NOTHING.merge("burned" => [ verdict.id ]), stakes.sweep!
    assert_equal [ "burned", verdict.stake_receipt["tx"] ], verdict.reload.as_json.values_at("stake_state", "burn_tx")
    assert_match(/Burned 50 USDC/, verdict.as_json["receipt"])
    assert_match(/was burned/, told("burned"))
    assert_equal NOTHING, stakes.sweep!
  end

  test "a burn is not started while the payer may still be paying, and a payment still open after a day defaults instead" do
    verdict = forms_ran_out
    mission = Mission.create!(assignee: @skipsy, title: "x", brief: "x", realm: "household", status: "leased", lease_token: "t")
    verdict.update!(stake_mission_id: mission.id)
    assert_equal NOTHING, stakes.sweep!
    assert_equal "owed", verdict.reload.stake_state

    travel_to Time.utc(2026, 12, 26, 9, 2)
    assert_equal NOTHING.merge("defaulted" => [ verdict.id ]), stakes.sweep!
    assert_match(/not burned in case that payment went through/, told("defaulted"))
  end

  test "a burn that cannot be done says why and defaults; a node out of reach is waited on for a day" do
    chain = FakeChain.new
    chain.usdc = 20 * 10**6
    verdict = forms_ran_out(chain)
    assert_equal NOTHING.merge("defaulted" => [ verdict.id ]), stakes.sweep!
    assert_match(/burn wallet #{WALLET} holds 20 USDC, short of 50. tester still owes it/, told("defaulted"))
    assert_empty chain.sent

    Intention.sole.verdicts.delete_all
    chain = FakeChain.new
    chain.down = true
    verdict = forms_ran_out(chain)
    assert_equal NOTHING, stakes.sweep!
    assert_equal [ "owed", 1 ], [ verdict.reload.stake_state, verdict.stake_attempts.count { |a| a["recipient"] == "burn" } ]
    travel_to Time.utc(2026, 12, 26, 9, 2)
    assert_equal NOTHING.merge("defaulted" => [ verdict.id ]), stakes.sweep!
    assert_match(/node did not answer/, told("defaulted"))

    Intention.sole.verdicts.delete_all
    verdict = forms_ran_out(FakeChain.new.tap { |c| c.chain_id = 1 })
    stakes.sweep!
    assert_match(/on chain 1, not Base/, told("defaulted"))

    Intention.sole.verdicts.delete_all
    verdict = forms_ran_out
    ENV["HOB_STAKE_WEEKLY_CAP"] = "40"
    stakes.sweep!
    assert_equal "defaulted", verdict.reload.stake_state
    assert_match(/would pass the weekly cap of 40/, told("defaulted"))
  end

  test "a burn the chain rejects, or whose nonce something else took, is defaulted; two burns never share a nonce" do
    chain = FakeChain.new
    verdict = forms_ran_out(chain)
    stakes.sweep!
    chain.land!("0x0")
    travel 15.minutes
    assert_equal NOTHING.merge("defaulted" => [ verdict.id ]), stakes.sweep!
    assert_match(/chain rejected the transfer/, told("defaulted"))

    Intention.sole.verdicts.delete_all
    chain = FakeChain.new
    verdict = forms_ran_out(chain)
    stakes.sweep!
    chain.mined += 1 # something else from the wallet landed at that nonce
    travel 15.minutes
    stakes.sweep!
    assert_equal "defaulted", verdict.reload.stake_state
    assert_match(/took its place \(nonce 3\)/, told("defaulted"))

    IntentionVerdict.create!(verdict.attributes.except("id", "created_at", "updated_at", "week")
                                    .merge("week" => verdict.week - 7, "stake_state" => "burning",
                                           "stake_receipt" => { "nonce" => 3, "from" => WALLET, "raw" => "0x02", "tx" => "0x#{'1' * 64}" }))
    assert_equal 4, Intentions::Burn.nonce(FakeChain.new, WALLET), "the node does not know of nonce 3 yet; hob does"
  end

  test "a recipient at its yearly cap is passed over" do
    StakeRecipient.find_by!(name: "badpac").update!(yearly_cap: 40)
    verdict = broken
    travel_to Time.utc(2026, 12, 22, 9, 5)
    assert_equal "worsepac", pay(verdict) { stakes.start({ "verdict" => verdict.id }, by: @skipsy) }.dig("recipient", "name")
    StakeRecipient.find_by!(name: "worsepac").update!(enabled: false)
    assert_match(/no recipient can take this stake/, pay(verdict) { assert_raises(Intentions::Invalid) { stakes.start({ "verdict" => verdict.id }, by: @skipsy) } }.message)
  end

  test "ten capabilities; a person approves recipients and disputes, and the payer's fill runs through the sentinel with the card hidden" do
    caps = Capability.where("name LIKE 'intentions.%'").index_by(&:name)
    assert_equal 10, caps.size
    assert_equal %w[intentions.recipient.set intentions.set intentions.stake.dispute], caps.values.select(&:requires_person?).map(&:name).sort

    verdict = broken
    travel_to Time.utc(2026, 12, 22, 9, 5)
    policy!(@skipsy, "intentions.*", "allow")
    policy!(@skipsy, "browse.*", "allow")
    submit = ->(capability, arguments) { as(@skipsy, realm: "personal") { Sentinel.submit!(agent: @skipsy, capability: capability, arguments: arguments, reason: "paying the stake") } }
    plan = submit.("intentions.stake.begin", "verdict" => verdict.id)
    assert_equal "completed", plan.status, plan.error.to_s
    opened = submit.("browse.open", "goal" => "Pay tester's stake to Bad PAC", "url" => FORM, "domains" => plan.result.dig("recipient", "domains"))
    assert_equal "completed", opened.status, opened.error.to_s
    filled = submit.("intentions.stake.fill", "verdict" => verdict.id, "session" => opened.result.dig("session", "id"), "ref" => "e1", "field" => "card_number")
    assert_equal "completed", filled.status, filled.error.to_s
    refute_includes SentinelRequest.find(filled.id).attributes.to_json, "4242"
    assert_equal "pending", submit.("intentions.stake.dispute", "verdict" => verdict.id, "reason" => "no").status
  end
end
