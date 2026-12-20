module Intentions
  # What becomes of a broken week's stake (INTENTIONS.md, "The stake").
  #
  # A stake is `owed` from the verdict and payable after GRACE. In the
  # grace the person may dispute the count, which gives the intention's
  # arbiter until DISPUTE_WINDOW after the verdict to rule; with no ruling
  # it is paid. Only the arbiter can waive one. When it falls due, the
  # sweep queues a mission for the payer (the agent that judges on
  # Mondays), who opens the recipient's donation form in the household
  # browser and fills it. The card is hob's to type: the payer names the
  # field and never sees the value (Browse.type_secret). A form that fails
  # is tried again, at another recipient when there is one, until DEADLINE
  # after it fell due; then the stake is burned (Intentions::Burn) when hob
  # holds a burn wallet, and otherwise `defaulted`, with everyone watching
  # told to collect it by hand.
  #
  # Nothing is paid unless hob is armed: a card (HOB_STAKE_CARD) and a
  # weekly cap (HOB_STAKE_WEEKLY_CAP) are both set. The cap here is a
  # second fence; the first is the card's own limit.
  module Stakes
    GRACE = 24.hours
    DISPUTE_WINDOW = 72.hours
    RETRY = 6.hours
    DEADLINE = 3.days
    PURPOSE = "stake".freeze
    # What the payer may ask hob to type, and where each comes from in the card.
    CARD_FIELDS = %w[card_number card_expiry card_exp_month card_exp_year card_cvc card_zip card_name].freeze
    RECIPIENT_ATTRIBUTES = %w[name title url domains note yearly_cap realm enabled].freeze
    DISPUTE_ATTRIBUTES = %w[verdict reason].freeze
    RULE_ATTRIBUTES = %w[verdict ruling reason].freeze
    RULINGS = %w[waive uphold].freeze
    BEGIN_ATTRIBUTES = %w[verdict].freeze
    FILL_ATTRIBUTES = %w[verdict session ref field].freeze
    SETTLE_ATTRIBUTES = %w[verdict outcome recipient receipt].freeze
    OUTCOMES = %w[paid failed].freeze
    TEXT_LIMIT = 2000

    MISSION_TITLE = "Pay a broken week's stake".freeze
    MISSION_BRIEF = <<~BRIEF.squish
      A week was broken and its stake is due. The verdict's id is in this mission's payload. Ask for
      intentions.stake.begin with it: you get the amount, the recipient and its donation form, the domains the visit may
      touch, and the contributor's details. Open the form with browse.open, giving exactly those domains. Make a
      one-time contribution of exactly that amount: never recurring, never a tip, never an added donation, and untick
      anything pre-ticked that adds to it. Type the contributor's details yourself. For the card, ask for
      intentions.stake.fill with the session, the field's ref and which card field it is: hob types it, and you will
      not see it. Submit once. When the page confirms the contribution, report intentions.stake.settle with
      `outcome: paid` and the confirmation as the page gave it. If you cannot finish (the form changed, a captcha, a
      decline), close the session and report `outcome: failed` with what happened; never submit twice, and never
      report paid without a confirmation page. Then tell the person, plainly, what was paid and to whom.
    BRIEF

    module_function

    # -- configuration -------------------------------------------------------

    # { number, exp_month, exp_year, cvc, zip, name } from HOB_STAKE_CARD.
    def card
      JSON.parse(ENV["HOB_STAKE_CARD"].presence || "{}")
    rescue JSON::ParserError
      {}
    end

    # What the form asks of whoever is giving: { first_name, last_name, email,
    # phone, address, city, state, zip, employer, occupation }.
    def contributor
      JSON.parse(ENV["HOB_STAKE_CONTRIBUTOR"].presence || "{}")
    rescue JSON::ParserError
      {}
    end

    def weekly_cap
      ENV["HOB_STAKE_WEEKLY_CAP"].to_s.match?(/\A\d+(\.\d+)?\z/) ? ENV["HOB_STAKE_WEEKLY_CAP"].to_d : 0.to_d
    end

    def armed?
      weekly_cap.positive? && card["number"].present?
    end

    # The value of a card field, as a form wants it.
    def card_value(field)
      held = card
      case field.to_s
      when "card_number" then held["number"].to_s.delete(" -").presence
      when "card_exp_month" then held["exp_month"].to_s.rjust(2, "0").presence if held["exp_month"].present?
      when "card_exp_year" then held["exp_year"].to_s.presence
      when "card_expiry" then "#{held['exp_month'].to_s.rjust(2, '0')}/#{held['exp_year'].to_s.last(2)}" if held["exp_month"].present? && held["exp_year"].present?
      when "card_cvc" then held["cvc"].to_s.presence
      when "card_zip" then held["zip"].to_s.presence
      when "card_name" then held["name"].to_s.presence
      end
    end

    # The agent that pays: the one that judges on Mondays (Intentions.watch!).
    def payer
      Schedule.find_by(created_by: nil, name: Intentions::WATCH_NAME, enabled: true)&.assignee
    end

    # -- recipients ----------------------------------------------------------

    def recipients(enabled_only: false)
      scope = StakeRecipient.order(:name)
      { "recipients" => (enabled_only ? scope.enabled : scope).map(&:as_json), "armed" => armed? }
    end

    # A person adds somewhere a stake can go, or enables or disables one.
    def recipient_set(attrs, by:)
      attrs = Intentions.known!(attrs, RECIPIENT_ATTRIBUTES, "attribute")
      raise Invalid, "a recipient is a person's to choose; #{by&.name || 'nobody'} is not a person" unless by&.trusted?

      recipient = StakeRecipient.find_or_initialize_by(name: attrs["name"].to_s.strip.downcase)
      created = recipient.new_record?
      recipient.assign_attributes(attrs.slice("title", "url", "note").compact)
      recipient.domains = Array(attrs["domains"]) if attrs.key?("domains") || created
      recipient.yearly_cap = attrs["yearly_cap"].nil? ? nil : Intentions.number!(attrs["yearly_cap"], "yearly_cap") if attrs.key?("yearly_cap")
      recipient.enabled = attrs["enabled"] != false if attrs.key?("enabled")
      recipient.realm = attrs["realm"].presence || Current.clearance || "household" if created
      recipient.created_by = by if created
      raise Invalid, recipient.errors.full_messages.to_sentence unless recipient.save

      { "recipient" => recipient.as_json, "created" => created }
    end

    # -- the grace: dispute and ruling ---------------------------------------

    # The person says the count is wrong. Only in the grace, only once, and
    # only when someone was named who can rule on it.
    def dispute(attrs, by:)
      attrs = Intentions.known!(attrs, DISPUTE_ATTRIBUTES, "attribute")
      verdict = verdict!(attrs["verdict"])
      reason = text!(attrs["reason"], "reason")
      arbiter = verdict.terms["arbiter"]
      raise Invalid, "only #{verdict.intention.principal.name} can dispute this" unless by == verdict.intention.principal
      raise Invalid, "nothing is owed on this verdict (#{verdict.stake_state})" unless verdict.owed?
      raise Invalid, "no arbiter was named for that week, so there is nobody to rule on a dispute" if arbiter.blank?
      raise Invalid, "this verdict was already disputed" if verdict.disputed?
      raise Invalid, "the grace ended at #{verdict.stake_due_at.utc.iso8601}" unless verdict.stake_due_at > Time.current

      verdict.update!(disputed_at: Time.current, dispute: reason, stake_due_at: verdict.created_at + DISPUTE_WINDOW)
      tell(verdict, [ arbiter ], "disputed",
           "#{verdict.intention.principal.name} disputes #{headline(verdict)}: #{reason} You have until " \
           "#{local(verdict.stake_due_at)} to waive or uphold it (intentions.stake.rule); with no ruling it is paid.")
      { "verdict" => verdict.as_json }
    end

    # The arbiter lets a stake off, or says it stands. A waiver needs no
    # dispute: the arbiter may know the count was wrong before anyone says.
    def rule(attrs, by:)
      attrs = Intentions.known!(attrs, RULE_ATTRIBUTES, "attribute")
      verdict = verdict!(attrs["verdict"])
      ruling = attrs["ruling"].to_s
      reason = text!(attrs["reason"], "reason")
      raise Invalid, "ruling is one of #{RULINGS.join(', ')}" unless RULINGS.include?(ruling)
      raise Invalid, "#{by.name} is not the arbiter of this verdict" unless verdict.terms["arbiter"].present? && by.name == verdict.terms["arbiter"]
      raise Invalid, "nothing is owed on this verdict (#{verdict.stake_state})" unless verdict.owed?
      raise Invalid, "this verdict was already ruled on" if verdict.ruling.present?
      raise Invalid, "there is no dispute to uphold" if ruling == "uphold" && !verdict.disputed?

      if ruling == "waive"
        verdict.update!(ruling: "waived", ruling_reason: reason, ruled_by: by.name, stake_state: "waived", stake_settled_at: Time.current)
        cancel_mission(verdict)
      else
        verdict.update!(ruling: "upheld", ruling_reason: reason, ruled_by: by.name, stake_due_at: Time.current)
      end
      tell(verdict, watchers(verdict) - [ by.name ], verdict.ruling,
           "#{by.name} #{verdict.ruling} #{headline(verdict)}: #{reason}")
      { "verdict" => verdict.as_json }
    end

    # -- paying ----------------------------------------------------------------

    # Run by StakeSweepJob. Watches the burns that are out, queues a payment
    # mission for each stake that has fallen due, and burns or defaults the
    # ones no form would take.
    # -> { queued, burning, burned, defaulted: [verdict ids] }
    def sweep!(now: Time.current)
      report = { "queued" => [], "burning" => [], "burned" => [], "defaulted" => [] }
      exclusively { sweep_into(report, now) } || report
    end

    # One sweep at a time, so two never sign a burn for the same stake or the
    # same nonce: a session advisory lock (as PersonaLife#exclusively). A
    # sweep that finds one running leaves it to finish. -> the block's value,
    # or nil when another sweep holds the lock
    def exclusively
      connection = ActiveRecord::Base.connection
      # Never from the query cache: a cached "true" is a lock not taken.
      return nil unless connection.uncached { connection.select_value("SELECT pg_try_advisory_lock(hashtext('stakes:sweep'))") }

      begin
        yield
      ensure
        connection.uncached { connection.select_value("SELECT pg_advisory_unlock(hashtext('stakes:sweep'))") }
      end
    end

    def sweep_into(report, now)
      IntentionVerdict.where(stake_state: "burning").includes(intention: :principal).find_each do |verdict|
        case (result = Burn.check!(verdict))
        when :burned
          burned!(verdict, now)
          report["burned"] << verdict.id
        when :waiting then nil
        else
          default!(verdict, "It could not be burned: #{result}.")
          report["defaulted"] << verdict.id
        end
      end
      IntentionVerdict.owed.where(stake_due_at: ..now).includes(intention: :principal).find_each do |verdict|
        if now > verdict.stake_due_at + DEADLINE
          outcome = give_up!(verdict, now)
          report[outcome] << verdict.id if report.key?(outcome)
        elsif (mission = queue_payment(verdict, now))
          report["queued"] << verdict.id
          Rails.logger.info("stakes: mission #{mission.id} to pay verdict #{verdict.id}")
        end
      end
      report
    end

    # The payer asks what to pay. -> { verdict, amount, currency, recipient,
    # contributor, card_fields, rules }
    def start(attrs, by:)
      attrs = Intentions.known!(attrs, BEGIN_ATTRIBUTES, "attribute")
      verdict = payable!(attrs["verdict"], by)
      recipient = choose(verdict) or raise Invalid, "no recipient can take this stake: every one is disabled or at its yearly cap"

      { "verdict" => verdict.as_json, "amount" => verdict.stake_owed.to_f, "currency" => verdict.terms["currency"],
        "recipient" => recipient.as_json, "contributor" => contributor,
        "card_fields" => CARD_FIELDS.select { |field| card_value(field).present? },
        "rules" => "Open the form with browse.open and domains #{recipient.domains.to_json}. One contribution of exactly " \
                   "#{Intentions.number(verdict.stake_owed)} #{verdict.terms['currency']}, one time, no extras. hob types the card " \
                   "(intentions.stake.fill). Report the end with intentions.stake.settle." }
    end

    # hob types one card field into the payer's session. The session must be
    # the payer's own, shut in to one of the verdict's recipients, and on
    # that recipient's form right now. -> the page, with the value hidden
    def fill(attrs, by:)
      attrs = Intentions.known!(attrs, FILL_ATTRIBUTES, "attribute")
      verdict = payable!(attrs["verdict"], by)
      field = attrs["field"].to_s
      raise Invalid, "field is one of #{CARD_FIELDS.join(', ')}" unless CARD_FIELDS.include?(field)

      value = card_value(field) or raise Invalid, "hob holds no #{field}"
      page = Browse.state(attrs["session"])
      session = BrowseSession.find(page.dig("session", "id"))
      recipient = candidates(verdict).find { |candidate| candidate.holds?(page.dig("session", "url")) }
      raise Invalid, "the card is typed only on a recipient's own form; this tab is at #{page.dig('session', 'url')}" if recipient.nil?
      unless session.domains.any? && session.domains.all? { |domain| recipient.holds?("https://#{domain.sub(/\A\*\./, '')}/") }
        raise Invalid, "open the session with domains #{recipient.domains.to_json} and nothing more, so the card cannot leave them"
      end

      Browse.type_secret(session.id, ref: attrs["ref"], field: field, value: value, purpose: "#{PURPOSE}:#{verdict.id}")
            .merge("filled" => field, "recipient" => recipient.name)
    end

    # The payer says how it ended. `paid` settles the stake for good;
    # `failed` is written down and the sweep tries again later.
    def settle(attrs, by:)
      attrs = Intentions.known!(attrs, SETTLE_ATTRIBUTES, "attribute")
      verdict = payable!(attrs["verdict"], by, cap: false)
      outcome = attrs["outcome"].to_s
      raise Invalid, "outcome is one of #{OUTCOMES.join(', ')}" unless OUTCOMES.include?(outcome)

      receipt = text!(attrs["receipt"], "receipt")
      recipient = candidates(verdict).find { |candidate| candidate.name == attrs["recipient"].to_s }
      raise Invalid, "recipient is one of #{candidates(verdict).map(&:name).join(', ')}" if recipient.nil?

      if outcome == "paid"
        verdict.update!(stake_state: "paid", stake_recipient: recipient.name, stake_settled_at: Time.current,
                        stake_receipt: { "text" => receipt, "by" => by.name, "at" => Time.current.utc.iso8601 })
        tell(verdict, watchers(verdict) - [ by.name ], "paid",
             "#{headline(verdict)} was paid to #{recipient.title}. #{receipt.truncate(300)}")
      else
        attempt = { "at" => Time.current.utc.iso8601, "recipient" => recipient.name, "by" => by.name, "error" => receipt }
        verdict.update!(stake_attempts: verdict.stake_attempts + [ attempt ])
      end
      BrowseSession.open.where(purpose: "#{PURPOSE}:#{verdict.id}").find_each { |session| close_quietly(session) }
      { "verdict" => verdict.as_json }
    end

    # -- private ---------------------------------------------------------------

    def queue_payment(verdict, now)
      last = verdict.stake_mission_id && Mission.find_by(id: verdict.stake_mission_id)
      return if last && !last.settled?

      # After a try that ended, by the payer's report or by the mission
      # itself, wait before the next.
      tried = [ last&.updated_at, verdict.stake_attempts.last&.then { |attempt| Time.iso8601(attempt["at"]) } ].compact.max
      return if tried && tried > now - RETRY

      agent = payer
      return Rails.logger.warn("stakes: verdict #{verdict.id} is due and nobody pays (hob:intentions:watch names the payer)") if agent.nil?
      # The sweep runs in the jobs app, which holds no card (the payer's
      # capabilities, on the web app, type it): the cap, set on both, is what
      # it can see of being armed.
      return Rails.logger.warn("stakes: verdict #{verdict.id} is due and HOB_STAKE_WEEKLY_CAP is not set here") unless weekly_cap.positive?

      mission = Mission.create!(assignee: agent, title: MISSION_TITLE, brief: MISSION_BRIEF, realm: verdict.realm,
                                payload: { "kind" => "stake", "verdict" => verdict.id, "intention" => verdict.intention.name })
      verdict.update!(stake_mission_id: mission.id)
      mission
    end

    # No form took it in DEADLINE. Burn it, unless a payment may still be
    # going through (a mission the payer holds, or a session it typed the
    # card into): spending twice is worse than waiting. -> "burning",
    # "defaulted", or nil while it waits
    def give_up!(verdict, now)
      if paying?(verdict)
        return nil unless now > verdict.stake_due_at + DEADLINE + Burn::PATIENCE

        default!(verdict, "A payment was still under way after #{(DEADLINE + Burn::PATIENCE).inspect}, so it was not burned in case that payment went through.")
        return "defaulted"
      end

      cancel_mission(verdict)
      case (result = Burn.start!(verdict, spent: spent_this_week, cap: weekly_cap, now: now))
      when :burning
        tell(verdict, watchers(verdict), "burning",
             "#{headline(verdict)}: no form would take it in #{DEADLINE.inspect}, so hob is burning it: " \
             "#{Intentions.number(verdict.stake_owed)} USDC to an address nobody can spend from. #{Burn.link(verdict)}")
        "burning"
      when :waiting
        return nil unless now > verdict.stake_due_at + DEADLINE + Burn::PATIENCE

        default!(verdict, "It could not be burned: the burn wallet's node did not answer for #{Burn::PATIENCE.inspect}.")
        "defaulted"
      else
        default!(verdict, "It could not be burned: #{result}.")
        "defaulted"
      end
    end

    def paying?(verdict)
      mission = verdict.stake_mission_id && Mission.find_by(id: verdict.stake_mission_id)
      mission&.status == "leased" || BrowseSession.open.where(purpose: "#{PURPOSE}:#{verdict.id}").exists?
    end

    def burned!(verdict, now)
      verdict.update!(stake_state: "burned", stake_settled_at: now,
                      stake_receipt: verdict.stake_receipt.merge("text" => "Burned #{Intentions.number(verdict.stake_owed)} USDC: #{Burn.link(verdict)}"))
      tell(verdict, watchers(verdict), "burned", "#{headline(verdict)} was burned. #{Burn.link(verdict)}")
    end

    def default!(verdict, why = nil)
      verdict.update!(stake_state: "defaulted", stake_settled_at: Time.current)
      cancel_mission(verdict)
      tell(verdict, watchers(verdict), "defaulted",
           [ "#{headline(verdict)} could not be paid: no form would take it in #{DEADLINE.inspect}.", why,
             "#{verdict.intention.principal.name} still owes it. Collect it by hand." ].compact.join(" "))
    end

    # What hob has spent on stakes in the last 7 days, burns included.
    def spent_this_week
      IntentionVerdict.where(stake_state: %w[paid burned], stake_settled_at: 7.days.ago..)
                      .or(IntentionVerdict.where(stake_state: "burning")).sum(:stake_owed)
    end

    def cancel_mission(verdict)
      mission = verdict.stake_mission_id && Mission.find_by(id: verdict.stake_mission_id)
      mission.update!(status: "cancelled", lease_token: nil) if mission && !mission.settled?
    end

    def close_quietly(session)
      session.browser.adapter.close(session.remote_id)
      session.close!("closed", "the stake was settled")
    rescue Browse::Error
      session.close!("lost", "the stake was settled")
    end

    # A verdict this agent may pay now: owed, due, theirs to pay, and inside
    # the week's cap.
    def payable!(ref, by, cap: true)
      verdict = verdict!(ref)
      raise Invalid, "#{by.name} does not pay stakes; #{payer&.name || 'nobody'} does" unless payer && by == payer
      raise Invalid, "nothing is owed on this verdict (#{verdict.stake_state})" unless verdict.owed?
      raise Invalid, "this stake is not due until #{verdict.stake_due_at.utc.iso8601}" unless verdict.payable?
      raise Invalid, "hob is not armed to pay: it needs a card and a weekly cap" unless armed?

      spent = spent_this_week
      if cap && spent + verdict.stake_owed > weekly_cap
        raise Invalid, "paying #{Intentions.number(verdict.stake_owed)} would pass the weekly cap of #{Intentions.number(weekly_cap)} " \
                       "(#{Intentions.number(spent)} paid in the last 7 days)"
      end

      verdict
    end

    # The verdict's recipients that can still be paid, least tried first,
    # then least paid this year: stakes are spread, not piled on one.
    def candidates(verdict)
      new_year = Time.current.in_time_zone(Intentions.zone).beginning_of_year
      paid = IntentionVerdict.where(stake_state: "paid", stake_settled_at: new_year..).group(:stake_recipient).sum(:stake_owed)
      tried = verdict.stake_attempts.map { |attempt| attempt["recipient"] }.tally
      StakeRecipient.enabled.where(name: Array(verdict.terms["forfeit_to"])).to_a
                    .reject { |r| r.yearly_cap && paid.fetch(r.name, 0) + verdict.stake_owed > r.yearly_cap }
                    .sort_by { |r| [ tried.fetch(r.name, 0), paid.fetch(r.name, 0), r.name ] }
    end

    def choose(verdict)
      candidates(verdict).first
    end

    def verdict!(ref)
      raise Invalid, "verdict is required: its id, from intentions.list" if ref.blank?

      IntentionVerdict.includes(intention: :principal).find_by(id: ref.to_s) or raise NotFound, "no verdict #{ref}"
    end

    def text!(value, label)
      text = value.to_s.strip
      raise Invalid, "#{label} is required" if text.blank?

      text.truncate(TEXT_LIMIT)
    end

    def watchers(verdict)
      intention = verdict.intention
      ([ intention.principal.name, verdict.terms["arbiter"] ] + intention.terms_for(verdict.week)["witnesses"]).compact.uniq
    end

    def headline(verdict)
      "#{verdict.intention.principal.name}'s #{Intentions.number(verdict.stake_owed)} #{verdict.terms['currency']} stake " \
        "(#{verdict.intention.title}, week of #{verdict.week.iso8601})"
    end

    def local(time)
      time.in_time_zone(Intentions.zone).strftime("%A %H:%M")
    end

    def tell(verdict, names, what, body)
      Principal.where(name: names).find_each do |principal|
        Notify.principal(principal, title: "hob: stake #{what}", body: body, tags: "moneybag")
      end
    end
  end
end
