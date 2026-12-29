namespace :hob do
  desc "Onboard a surface: mint its hob key and set HOB_URL/HOB_ADDR/HOB_KEY on its Coolify app. " \
       "bin/rails \"hob:provision[surface,coolify_app_uuid,clearance=personal,principal=jenner]\" (RESTART=0 to skip the restart)"
  task :provision, [ :surface, :app, :clearance, :principal ] => :environment do |_task, args|
    if args[:surface].blank? || args[:app].blank?
      abort "usage: bin/rails \"hob:provision[surface,coolify_app_uuid,clearance=personal,principal=jenner]\""
    end

    result = Provision.new.call(surface: args[:surface], app: args[:app],
                                clearance: args[:clearance].presence || "personal",
                                principal: args[:principal].presence || "jenner",
                                restart: ENV["RESTART"] != "0")
    puts "#{result.surface}: set #{result.env.join(', ')} on #{result.app}; " \
         "rotated #{result.rotated} old key(s); #{result.restarted ? 'restart queued' : 'not restarted'}"
  end
end

namespace :hob do
  desc "Onboard an external agent (SENTINEL.md): create its principal and mint a key, shown once. " \
       "bin/rails \"hob:agent[muse,clearance=household,surface=muse]\" CHANNEL=https://ntfy.sh/<topic> " \
       "(re-running rotates the key; with a clearance, it also moves the agent's own grant to it)"
  task :agent, [ :name, :clearance, :surface ] => :environment do |_task, args|
    abort "usage: bin/rails \"hob:agent[name,clearance=household,surface=name]\" CHANNEL=" if args[:name].blank?

    requested = args[:clearance].presence
    Realm.rank_of(requested || "household")
    agent = Principal.find_or_create_by!(name: args[:name]) { |p| p.kind = "agent"; p.max_clearance = requested || "household" }
    abort "#{agent.name} is a #{agent.kind}, not an agent" unless agent.agent?
    # A key's clearance is min(key default, principal grant), so a key minted
    # above the grant would be a household key with a personal label. A named
    # clearance moves the grant, up or down; none keeps the agent's own.
    if requested && agent.max_clearance != requested
      puts "#{agent.name}: clearance #{agent.max_clearance} → #{requested}"
      agent.update!(max_clearance: requested)
    end
    clearance = agent.max_clearance
    agent.update!(channel: ENV["CHANNEL"]) if ENV.key?("CHANNEL")

    surface = args[:surface].presence || agent.name
    token = ApiKey.issue!(principal: agent, surface: surface, default_clearance: clearance)
    rotated = agent.api_keys.where(surface: surface).where.not(token_digest: ApiKey.digest(token)).destroy_all.size
    rules = agent.sentinel_policies.count + SentinelPolicy.where(principal_id: nil).count
    puts "#{agent.name}: agent key (shown once): #{token}"
    puts "clearance #{clearance}, surface #{surface}, rotated #{rotated} old key(s); " \
         "#{rules.zero? ? 'no policies yet — every request will be denied until you add some' : "#{rules} policy rule(s) apply"}"
    puts agent.channel.present? ? "missions announced on #{agent.channel}" : "no channel: #{agent.name} finds missions by polling only (hob:channel to set one)"
  end

  desc "Set a principal's channel: the ntfy topic that hears about its missions (queued for an agent; settled for whoever " \
       "queued them). bin/rails \"hob:channel[skipsy,https://ntfy.sh/hob-skipsy]\"; an empty URL clears it; no arguments lists them"
  task :channel, [ :principal, :url ] => :environment do |_task, args|
    if args[:principal].blank?
      Principal.order(:kind, :name).each { |p| puts "#{p.name.ljust(16)} #{p.kind.ljust(8)} #{p.channel || '-'}" }
      next
    end

    principal = Principal.find_by!(name: args[:principal])
    principal.update!(channel: args[:url])
    puts principal.channel.present? ? "#{principal.name}: missions announced on #{principal.channel}" : "#{principal.name}: no channel"
  end

  desc "Open or close an agent's inbox to hob.agent.message from its tier when the agent is cleared higher: " \
       "bin/rails \"hob:inbox[skipsy,open]\"; open|closed; no state shows it; no arguments lists the open ones"
  task :inbox, [ :agent, :state ] => :environment do |_task, args|
    if args[:agent].blank?
      open = Principal.agents.where(accepts_lower_messages: true).order(:name).pluck(:name)
      puts open.any? ? open.join("\n") : "no agent accepts messages from below its clearance"
      next
    end

    agent = Principal.agents.find_by!(name: args[:agent])
    case args[:state]
    when "open" then agent.update!(accepts_lower_messages: true)
    when "closed" then agent.update!(accepts_lower_messages: false)
    when nil, "" then nil
    else abort "state must be open or closed, got #{args[:state].inspect}"
    end
    puts "#{agent.name} (#{agent.max_clearance}): " \
         "#{agent.accepts_lower_messages? ? 'accepts' : 'refuses'} messages from agents below its clearance"
  end

  desc "List messages to agents, from agents (hob.agent.message) and surfaces (hob:surface:inbox), newest first, for a person to audit: bin/rails \"hob:messages[50]\""
  task :messages, [ :limit ] => :environment do |_task, args|
    rows = AgentMessage.newest_first.limit((args[:limit].presence || 50).to_i).includes(:sender, :recipient)
    puts "no agent messages" if rows.empty?
    rows.each do |m|
      puts "#{m.id}  #{m.created_at.utc.iso8601}  #{m.from_in_words} → #{m.recipient.name}  " \
           "#{m.read? ? "read #{m.read_at.utc.iso8601}" : 'unread'}  #{m.from_surface? ? "ref #{m.ref}" : "sentinel/#{m.sentinel_request_id}"}"
      puts "  #{m.body}"
    end
  end

  namespace :calendar do
    desc "Let an agent push calendar events for a person (hob.calendar.push): bin/rails \"hob:calendar:contributor[jenner,skipsy]\"; " \
         "REMOVE=1 takes it away again (what the agent already pushed stays until PURGE=1 goes with it)"
    task :contributor, [ :owner, :agent ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:calendar:contributor[owner,agent]\" REMOVE=1 PURGE=1" if args[:owner].blank? || args[:agent].blank?

      owner = Principal.find_by!(name: args[:owner])
      agent = Principal.find_by!(name: args[:agent])
      if ENV["REMOVE"] == "1"
        removed = CalendarContributor.where(owner: owner, agent: agent).delete_all
        purged = ENV["PURGE"] == "1" ? CalendarEvent.where(owner: owner, source_agent: agent).delete_all : 0
        puts "#{agent.name} #{removed.zero? ? 'was not pushing' : 'no longer pushes'} for #{owner.name}; #{purged} event(s) purged, " \
             "#{CalendarEvent.where(owner: owner, source_agent: agent).count} still in the mirror"
      else
        CalendarContributor.find_or_create_by!(owner: owner, agent: agent)
        puts "#{agent.name} may push calendar events for #{owner.name}"
      end
    end

    desc "List who may push calendar events for whom, and how much of the mirror each has filled"
    task contributors: :environment do
      rows = CalendarContributor.includes(:owner, :agent).order(:owner_id, :agent_id)
      puts "no calendar contributors; bin/rails \"hob:calendar:contributor[owner,agent]\"" if rows.empty?
      rows.each do |row|
        events = CalendarEvent.where(owner: row.owner, source_agent: row.agent)
        puts "#{row.agent.name} → #{row.owner.name}: #{events.count} event(s), #{events.where(visibility: 'details').count} with details, " \
             "last push #{events.maximum(:updated_at)&.utc&.iso8601 || 'never'}"
      end
    end

    # Calendar backends (CALENDARS.md): where the household's calendars are read from.
    desc "Register (or update) a calendar backend (CALENDARS.md). A feed: bin/rails \"hob:calendar:backend[kids-ics,ics,household]\" " \
         "URL_ENV=KIDS_ICS_URL (or URL=<the feed>) LABEL=Kids. Fastmail: bin/rails \"hob:calendar:backend[jenner-fastmail,fastmail,personal]\" " \
         "USERNAME=you@fastmail.com KEY_ENV=FASTMAIL_APP_PASSWORD (or KEY=). Any kind: OWNER=jenner CALENDARS=Family,Kids " \
         "VISIBILITY=free_busy TIME_ZONE=America/Los_Angeles ENABLED=0"
    task :backend, [ :name, :kind, :realm ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:calendar:backend[name,kind=ics|fastmail|caldav,realm=personal]\" URL= | URL_ENV= | USERNAME= KEY_ENV=" if args[:name].blank?

      Clearance.with("intimate") do
        row = CalendarBackend.find_or_initialize_by(name: args[:name])
        row.kind = args[:kind].presence || row.kind || "ics"
        row.realm = args[:realm].presence || row.realm || "personal"
        row.principal = Principal.find_by!(name: ENV["OWNER"]) if ENV["OWNER"].present?
        row.principal ||= Principal.find_by!(name: "jenner")
        config = row.config.dup
        # URL is a feed's address (a secret) or a CalDAV calendar home; KEY a password. Either can come from an env var instead.
        { "URL" => "url", "KEY" => "key" }.each do |env, key|
          config = config.except(key, "#{key}_env").merge(key => ENV[env]) if ENV[env].present?
          config = config.except(key, "#{key}_env").merge("#{key}_env" => ENV["#{env}_ENV"]) if ENV["#{env}_ENV"].present?
        end
        config["username"] = ENV["USERNAME"] if ENV["USERNAME"].present?
        config["name"] = ENV["LABEL"].presence if ENV.key?("LABEL")
        config["calendars"] = ENV["CALENDARS"].split(",").map(&:strip).compact_blank.presence if ENV.key?("CALENDARS")
        config["visibility"] = ENV["VISIBILITY"].presence if ENV.key?("VISIBILITY")
        config["time_zone"] = ENV["TIME_ZONE"].presence if ENV.key?("TIME_ZONE")
        row.config = config.compact
        row.enabled = ENV["ENABLED"] != "0" if ENV.key?("ENABLED")
        created = row.new_record?
        row.save!
        puts "#{row.name}: #{created ? 'registered' : 'updated'}; #{row.kind}, realm #{row.realm}, owner #{row.principal.name}, " \
             "#{row.free_busy? ? 'free/busy only' : 'with details'}, floating times in #{row.time_zone.tzinfo.name}" \
             "#{row.config['calendars'] ? ", only #{row.config['calendars'].join(', ')}" : ''}#{row.enabled? ? '' : ', disabled'}"
        row.config.slice("url_env", "key_env").each_value { |env| puts "  #{env} is not set in this environment" if ENV[env].blank? }
        puts "check it: bin/rails \"hob:calendar:check[#{row.name}]\""
      end
    end

    desc "List calendar backends and whether each answers"
    task backends: :environment do
      Clearance.with("intimate") do
        rows = CalendarBackend.includes(:principal).order(:name)
        puts "no calendar backends; bin/rails \"hob:calendar:backend[name,ics,realm]\" URL_ENV=" if rows.empty?
        rows.each do |row|
          state = "disabled" unless row.enabled?
          state ||= begin
            row.adapter.check && "reachable"
          rescue Calendars::Error => e
            "unreachable: #{e.message}"
          end
          puts "#{row.name.ljust(24)} #{row.kind.ljust(9)} #{row.realm.ljust(10)} #{row.principal.name.ljust(10)} " \
               "#{(row.free_busy? ? 'free_busy' : 'details').ljust(9)} #{state}"
        end
      end
    end

    desc "Ask one calendar backend how it is, and which calendars it reaches: bin/rails \"hob:calendar:check[jenner-fastmail]\""
    task :check, [ :name ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:calendar:check[name]\"" if args[:name].blank?

      Clearance.with("intimate") do
        row = CalendarBackend.find_by!(name: args[:name])
        begin
          status = row.adapter.check
          puts "#{row.name}: reachable"
          status.except("reachable").each { |name, value| puts "  #{name}: #{value.is_a?(String) ? value : value.to_json}" }
        rescue Calendars::Error => e
          abort "#{row.name}: #{e.class.name.demodulize.downcase}: #{e.message}"
        end
      end
    end
  end

  # Mail backends (MAIL.md): the household's mail accounts.
  namespace :mail do
    desc "Register (or update) a mail backend (MAIL.md): bin/rails \"hob:mail:backend[jenner-fastmail,fastmail,personal]\" " \
         "KEY_ENV=FASTMAIL_API_TOKEN (or KEY=<the token>). Any kind: OWNER=jenner MAILBOXES=Household,Receipts READ_ONLY=1 " \
         "URL=<a JMAP session URL; jmap only> ENABLED=0"
    task :backend, [ :name, :kind, :realm ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:mail:backend[name,kind=fastmail|jmap,realm=personal]\" KEY_ENV= | KEY=" if args[:name].blank?

      Clearance.with("intimate") do
        row = MailBackend.find_or_initialize_by(name: args[:name])
        row.kind = args[:kind].presence || row.kind || "fastmail"
        row.realm = args[:realm].presence || row.realm || "personal"
        row.principal = Principal.find_by!(name: ENV["OWNER"]) if ENV["OWNER"].present?
        row.principal ||= Principal.find_by!(name: "jenner")
        config = row.config.dup
        config = config.except("key", "key_env").merge("key" => ENV["KEY"]) if ENV["KEY"].present?
        config = config.except("key", "key_env").merge("key_env" => ENV["KEY_ENV"]) if ENV["KEY_ENV"].present?
        config["url"] = ENV["URL"].presence if ENV.key?("URL")
        config["mailboxes"] = ENV["MAILBOXES"].split(",").map(&:strip).compact_blank.presence if ENV.key?("MAILBOXES")
        config["read_only"] = (ENV["READ_ONLY"] == "1" || nil) if ENV.key?("READ_ONLY")
        row.config = config.compact
        row.enabled = ENV["ENABLED"] != "0" if ENV.key?("ENABLED")
        created = row.new_record?
        row.save!
        puts "#{row.name}: #{created ? 'registered' : 'updated'}; #{row.kind}, realm #{row.realm}, owner #{row.principal.name}" \
             "#{row.confined? ? ", only #{row.config['mailboxes'].join(', ')}" : ''}#{row.read_only? ? ', read-only' : ''}" \
             "#{row.enabled? ? '' : ', disabled'}"
        puts "  #{row.config['key_env']} is not set in this environment" if row.config["key_env"].present? && ENV[row.config["key_env"]].blank?
        puts "check it: bin/rails \"hob:mail:check[#{row.name}]\""
      end
    end

    desc "List mail backends and whether each answers"
    task backends: :environment do
      Clearance.with("intimate") do
        rows = MailBackend.includes(:principal).order(:name)
        puts "no mail backends; bin/rails \"hob:mail:backend[name,fastmail,realm]\" KEY_ENV=" if rows.empty?
        rows.each do |row|
          state = "disabled" unless row.enabled?
          state ||= begin
            row.adapter.check && "reachable"
          rescue Email::Error => e
            "unreachable: #{e.message}"
          end
          puts "#{row.name.ljust(24)} #{row.kind.ljust(9)} #{row.realm.ljust(10)} #{row.principal.name.ljust(10)} " \
               "#{(row.read_only? ? 'read-only' : 'read-write').ljust(10)} #{state}"
        end
      end
    end

    desc "Ask one mail backend how it is: the account, its mailboxes, and whether it can send: bin/rails \"hob:mail:check[jenner-fastmail]\""
    task :check, [ :name ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:mail:check[name]\"" if args[:name].blank?

      Clearance.with("intimate") do
        row = MailBackend.find_by!(name: args[:name])
        begin
          status = row.adapter.check
          puts "#{row.name}: reachable"
          status.except("reachable").each { |name, value| puts "  #{name}: #{value.is_a?(String) ? value : value.to_json}" }
          row.adapter.mailboxes.each { |mailbox| puts "    #{mailbox['path']}#{mailbox['role'] ? " (#{mailbox['role']})" : ''}" }
        rescue Email::Error => e
          abort "#{row.name}: #{e.class.name.demodulize.downcase}: #{e.message}"
        end
      end
    end
  end

  namespace :texts do
    desc "Register (or update) a text backend (TEXTS.md): bin/rails \"hob:texts:backend[jenner-messages,herald,http://mini.tailnet.ts.net:8379,personal]\" " \
         "KEY_ENV=HERALD_KEY (or KEY=<the key>). OWNER=jenner ADDR=<tailnet IP> READ_ONLY=1 ENABLED=0"
    task :backend, [ :name, :kind, :url, :realm ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:texts:backend[name,kind=herald,url,realm=personal]\" KEY_ENV= | KEY=" if args[:name].blank?

      Clearance.with("intimate") do
        row = TextBackend.find_or_initialize_by(name: args[:name])
        row.kind = args[:kind].presence || row.kind || "herald"
        row.realm = args[:realm].presence || row.realm || "personal"
        row.principal = Principal.find_by!(name: ENV["OWNER"]) if ENV["OWNER"].present?
        row.principal ||= Principal.find_by!(name: "jenner")
        config = row.config.dup
        config["url"] = args[:url] if args[:url].present?
        config = config.except("key", "key_env").merge("key" => ENV["KEY"]) if ENV["KEY"].present?
        config = config.except("key", "key_env").merge("key_env" => ENV["KEY_ENV"]) if ENV["KEY_ENV"].present?
        config["addr"] = ENV["ADDR"].presence if ENV.key?("ADDR")
        config["read_only"] = (ENV["READ_ONLY"] == "1" || nil) if ENV.key?("READ_ONLY")
        row.config = config.compact
        row.enabled = ENV["ENABLED"] != "0" if ENV.key?("ENABLED")
        created = row.new_record?
        row.save!
        puts "#{row.name}: #{created ? 'registered' : 'updated'}; #{row.kind} at #{row.url}, realm #{row.realm}, owner #{row.principal.name}" \
             "#{row.read_only? ? ', read-only' : ''}#{row.enabled? ? '' : ', disabled'}"
        puts "  #{row.config['key_env']} is not set in this environment" if row.config["key_env"].present? && ENV[row.config["key_env"]].blank?
        puts "check it: bin/rails \"hob:texts:check[#{row.name}]\""
      end
    end

    desc "List text backends and whether each answers"
    task backends: :environment do
      Clearance.with("intimate") do
        rows = TextBackend.includes(:principal).order(:name)
        puts "no text backends; bin/rails \"hob:texts:backend[name,herald,url,realm]\" KEY_ENV=" if rows.empty?
        rows.each do |row|
          state = "disabled" unless row.enabled?
          state ||= begin
            row.adapter.check && "reachable"
          rescue Texts::Error => e
            "unreachable: #{e.message}"
          end
          puts "#{row.name.ljust(24)} #{row.kind.ljust(8)} #{row.realm.ljust(10)} #{row.principal.name.ljust(10)} " \
               "#{(row.read_only? ? 'read-only' : 'read-send').ljust(10)} #{state}"
        end
      end
    end

    desc "Ask one text backend how it is: herald, the Messages database, Contacts, and the key: bin/rails \"hob:texts:check[jenner-messages]\""
    task :check, [ :name ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:texts:check[name]\"" if args[:name].blank?

      Clearance.with("intimate") do
        row = TextBackend.find_by!(name: args[:name])
        begin
          status = row.adapter.check
          puts "#{row.name}: reachable"
          status.except("reachable").each { |name, value| puts "  #{name}: #{value.is_a?(String) ? value : value.to_json}" }
        rescue Texts::Error => e
          abort "#{row.name}: #{e.class.name.demodulize.downcase}: #{e.message}"
        end
      end
    end
  end


  namespace :notes do
    desc "Register (or update) a note backend (NOTES.md): bin/rails \"hob:notes:backend[jenner-notes,quire,http://mini.tailnet.ts.net:8380,personal]\" " \
         "KEY_ENV=QUIRE_KEY (or KEY=<the key>). OWNER=jenner AGENT=<an agent whose own library it is; empty clears> ADDR=<tailnet IP> READ_ONLY=1 ENABLED=0"
    task :backend, [ :name, :kind, :url, :realm ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:notes:backend[name,kind=quire,url,realm=personal]\" KEY_ENV= | KEY=" if args[:name].blank?

      Clearance.with("intimate") do
        row = NoteBackend.find_or_initialize_by(name: args[:name])
        row.kind = args[:kind].presence || row.kind || "quire"
        row.realm = args[:realm].presence || row.realm || "personal"
        row.principal = Principal.find_by!(name: ENV["OWNER"]) if ENV["OWNER"].present?
        row.principal ||= Principal.find_by!(name: "jenner")
        row.agent = (Principal.find_by!(name: ENV["AGENT"]) if ENV["AGENT"].present?) if ENV.key?("AGENT")
        config = row.config.dup
        config["url"] = args[:url] if args[:url].present?
        config = config.except("key", "key_env").merge("key" => ENV["KEY"]) if ENV["KEY"].present?
        config = config.except("key", "key_env").merge("key_env" => ENV["KEY_ENV"]) if ENV["KEY_ENV"].present?
        config["addr"] = ENV["ADDR"].presence if ENV.key?("ADDR")
        config["read_only"] = (ENV["READ_ONLY"] == "1" || nil) if ENV.key?("READ_ONLY")
        row.config = config.compact
        row.enabled = ENV["ENABLED"] != "0" if ENV.key?("ENABLED")
        created = row.new_record?
        row.save!
        puts "#{row.name}: #{created ? 'registered' : 'updated'}; #{row.kind} at #{row.url}, realm #{row.realm}, owner #{row.principal.name}" \
             "#{row.agent ? ", #{row.agent.name}'s own" : ''}#{row.read_only? ? ', read-only' : ''}#{row.enabled? ? '' : ', disabled'}"
        puts "  #{row.config['key_env']} is not set in this environment" if row.config["key_env"].present? && ENV[row.config["key_env"]].blank?
        puts "check it: bin/rails \"hob:notes:check[#{row.name}]\""
      end
    end

    desc "List note backends and whether each answers"
    task backends: :environment do
      Clearance.with("intimate") do
        rows = NoteBackend.includes(:principal, :agent).order(:name)
        puts "no note backends; bin/rails \"hob:notes:backend[name,quire,url,realm]\" KEY_ENV=" if rows.empty?
        rows.each do |row|
          state = "disabled" unless row.enabled?
          state ||= begin
            row.adapter.check && "reachable"
          rescue Notes::Error => e
            "unreachable: #{e.message}"
          end
          puts "#{row.name.ljust(24)} #{row.kind.ljust(8)} #{row.realm.ljust(10)} #{row.principal.name.ljust(10)} " \
               "#{(row.agent ? "for #{row.agent.name}" : '').ljust(14)} " \
               "#{(row.read_only? ? 'read-only' : 'read-write').ljust(10)} #{state}"
        end
      end
    end

    desc "Ask one note backend how it is: quire, the Notes app, and the key's scope: bin/rails \"hob:notes:check[jenner-notes]\""
    task :check, [ :name ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:notes:check[name]\"" if args[:name].blank?

      Clearance.with("intimate") do
        row = NoteBackend.find_by!(name: args[:name])
        begin
          status = row.adapter.check
          puts "#{row.name}: reachable"
          status.except("reachable").each { |name, value| puts "  #{name}: #{value.is_a?(String) ? value : value.to_json}" }
        rescue Notes::Error => e
          abort "#{row.name}: #{e.class.name.demodulize.downcase}: #{e.message}"
        end
      end
    end
  end

  desc "Mint a key for an existing principal, shown once: bin/rails \"hob:key[jenner,phone]\" for the companion app " \
       "(clients/ios); the clearance defaults to the principal's own"
  task :key, [ :principal, :surface, :clearance ] => :environment do |_task, args|
    abort "usage: bin/rails \"hob:key[principal,surface,clearance=principal's]\"" if args[:principal].blank? || args[:surface].blank?

    principal = Principal.find_by!(name: args[:principal])
    clearance = args[:clearance].presence || principal.max_clearance
    Realm.rank_of(clearance)
    token = ApiKey.issue!(principal: principal, surface: args[:surface], default_clearance: clearance)
    puts "#{principal.name}: key for #{args[:surface]} (shown once): #{token}"
    puts "clearance #{clearance}; #{principal.trusted? ? 'a person: may decide petitions and register a phone' : "a #{principal.kind}: cannot decide or register a phone"}"
  end

  desc "Link a person to their identity at the household's OIDC provider so they can sign in to /admin: " \
       "bin/rails \"hob:link[jenner,<sub>]\" (the sign-in page shows the sub); an empty sub unlinks and ends their sessions"
  task :link, [ :principal, :subject ] => :environment do |_task, args|
    abort "usage: bin/rails \"hob:link[principal,subject]\"" if args[:principal].blank?

    principal = Principal.find_by!(name: args[:principal])
    abort "#{principal.name} is a #{principal.kind}; only people sign in" unless principal.trusted?
    principal.update!(oidc_subject: args[:subject])
    puts principal.oidc_subject ? "#{principal.name} signs in as #{principal.oidc_subject}" : "#{principal.name}: unlinked"
  end

  namespace :sentinel do
    desc "Set a policy rule. bin/rails \"hob:sentinel:policy[muse,hob.complete,review]\"; agent '*' = every agent; " \
         "GUIDANCE='...' CONSTRAINTS='{\"role\":[\"cheap-classifier\"]}' LIMITS='{\"per_day\":50}' " \
         "RELEASE='{\"down_to\":\"personal\",\"effect\":\"review\",\"guidance\":\"...\"}' (RELEASE=none takes it away)"
    task :policy, [ :agent, :capability, :effect ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:sentinel:policy[agent|*,capability|*,allow|deny|review|confirm]\"" if args[:effect].blank?

      principal = args[:agent] == "*" ? nil : Principal.find_by!(name: args[:agent])
      rule = SentinelPolicy.find_or_initialize_by(principal: principal, capability: args[:capability].presence || "*")
      rule.effect = args[:effect]
      rule.guidance = ENV["GUIDANCE"] if ENV.key?("GUIDANCE")
      rule.constraints = JSON.parse(ENV["CONSTRAINTS"]) if ENV["CONSTRAINTS"].present?
      rule.limits = JSON.parse(ENV["LIMITS"]) if ENV["LIMITS"].present?
      rule.save!
      rule.set_release!(ENV["RELEASE"] == "none" ? nil : JSON.parse(ENV["RELEASE"]), decider: nil, rationale: "hob:sentinel:policy") if ENV["RELEASE"].present?
      puts "#{principal&.name || 'every agent'} × #{rule.capability}: #{rule.effect}" \
           "#{rule.constraints.presence && " constraints #{rule.constraints.to_json}"}" \
           "#{rule.limits.presence && " limits #{rule.limits.to_json}"}" \
           "#{rule.release.presence && " release #{rule.release.to_json}"}"
    end

    desc "Set the charter: how far the steward may go with an agent's capability requests. " \
         "bin/rails \"hob:sentinel:charter[muse,allow|review|confirm|deny]\" GUIDANCE='...' LIMITS='{\"per_day\":10,\"builds_per_day\":3}'"
    task :charter, [ :agent, :effect ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:sentinel:charter[agent|*,allow|review|confirm|deny]\"" if args[:effect].blank?

      Rake::Task["hob:sentinel:policy"].invoke(args[:agent].presence || "*", Sentinel::Steward::CHARTER, args[:effect])
    end

    desc "List what agents sent down to a lower realm (SENTINEL.md, Releases), newest first. LIMIT=20 AGENT=meluzina"
    task releases: :environment do
      Clearance.with(Displays.top_realm) do
        rows = SentinelRequest.where.not(release: nil).recent.includes(:capability, :principal).limit((ENV["LIMIT"].presence || 20).to_i)
        rows = rows.where(principal: Principal.find_by!(name: ENV["AGENT"])) if ENV["AGENT"].present?
        puts "nothing has been released" if rows.empty?
        rows.each do |r|
          release = r.release
          puts "#{r.id}  #{r.created_at.utc.iso8601}  #{r.principal.name} → #{r.capability.name}  #{release['from']} → #{release['to']}  " \
               "#{r.status} (#{release['verdict']})#{'  RECALLED' if release['recalled_at']}"
          puts "  #{release['sink']}"
          puts "  #{release['rationale']}" if release["rationale"].present?
          puts "  arguments: #{r.arguments.to_json.truncate(400)}"
        end
      end
    end

    desc "Say a released request should not have gone out: what it put up comes down, and the grant's releases go to a " \
         "person from now on. bin/rails \"hob:sentinel:recall[<request id>,jenner]\" RATIONALE='...'"
    task :recall, [ :id, :person ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:sentinel:recall[<request id>,<person>]\"" if args[:id].blank? || args[:person].blank?

      Clearance.with(Displays.top_realm) do
        request = Sentinel::Release.recall!(SentinelRequest.find(args[:id]), by: Principal.find_by!(name: args[:person]), rationale: ENV["RATIONALE"])
        puts "recalled #{request.id}: took down #{request.release['taken_down'] || 'nothing'}; " \
             "#{request.principal.name}'s releases with #{request.capability.name} now wait for a person"
      end
    end

    desc "List requests and petitions waiting for a person"
    task pending: :environment do
      Clearance.with("intimate") do
        rows = SentinelRequest.pending.recent.includes(:capability, :principal)
        puts "no requests pending" if rows.empty?
        rows.each do |r|
          puts "#{r.id}  #{r.created_at.utc.iso8601}  #{r.principal.name} → #{r.capability.name}  (#{r.rationale})"
          puts "  arguments: #{r.arguments.to_json}"
          puts "  reason: #{r.reason}" if r.reason.present?
        end
        petitions = Petition.where(status: %w[pending failed]).recent.includes(:principal)
        puts "no petitions pending" if petitions.empty?
        petitions.each do |p|
          puts "#{p.id}  #{p.created_at.utc.iso8601}  #{p.principal.name} petitions [#{p.status}]: #{p.want}"
          puts "  steward: #{p.action} — #{p.rationale}" if p.action
          puts "  recommends: #{p.capability_name} at #{p.effect}" if p.capability_name
          puts "  spec: #{p.spec['description']}" if p.spec["description"].present?
          puts "  error: #{p.error}" if p.error.present?
          puts "  decide: bin/rails \"hob:sentinel:petition[#{p.id},grant|build|deny]\""
        end
      end
    end

    desc "List open petitions (pending, building, proposed, failed)"
    task petitions: :environment do
      Clearance.with("intimate") do
        rows = Petition.where(status: %w[pending building proposed failed]).recent.includes(:principal)
        puts "no open petitions" if rows.empty?
        rows.each do |p|
          puts "#{p.id}  #{p.status.ljust(9)}  #{p.principal.name}  #{p.capability_name || '-'}  #{p.want.truncate(70)}"
          puts "  #{p.pull_request}" if p.pull_request.present?
          puts "  mission #{p.mission_id}" if p.mission_id.present? && p.status == "building"
        end
      end
    end

    desc "Decide a petition as a person. bin/rails \"hob:sentinel:petition[<id>,grant|build|deny,jenner]\" " \
         "CAPABILITY= EFFECT=allow|review|confirm RATIONALE= GUIDANCE= CONSTRAINTS='{}' LIMITS='{}' " \
         "(left out: the steward's proposed ones; UNBOUNDED=1 grants without them)"
    task :petition, [ :id, :decision, :principal ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:sentinel:petition[id,grant|build|deny,principal=jenner]\"" if args[:id].blank? || args[:decision].blank?

      Clearance.with("intimate") do
        decider = Principal.find_by!(name: args[:principal].presence || "jenner")
        row = Sentinel.decide_petition!(
          Petition.find(args[:id]), decision: args[:decision], decider: decider,
          capability: ENV["CAPABILITY"].presence, effect: ENV["EFFECT"].presence, rationale: ENV["RATIONALE"].presence,
          guidance: ENV["GUIDANCE"].presence,
          constraints: ENV["CONSTRAINTS"].present? ? JSON.parse(ENV["CONSTRAINTS"]) : nil,
          limits: ENV["LIMITS"].present? ? JSON.parse(ENV["LIMITS"]) : nil,
          unbounded: ENV["UNBOUNDED"] == "1"
        )
        puts "#{row.id}: #{row.status}#{row.capability_name && " #{row.capability_name}"}#{row.effect && " at #{row.effect}"}" \
             "#{row.mission_id && row.status == 'building' ? " (mission #{row.mission_id})" : ''}#{row.error && " (#{row.error})"}"
      end
    end

    desc "Decide a pending request as a person. bin/rails \"hob:sentinel:decide[<id>,allow|deny,jenner]\" RATIONALE='...' " \
         "FABRICATED=1 (with deny: a spot-checked claim's quote was never said; the agent freezes)"
    task :decide, [ :id, :decision, :principal ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:sentinel:decide[id,allow|deny,principal=jenner]\"" if args[:id].blank? || args[:decision].blank?

      Clearance.with("intimate") do
        decider = Principal.find_by!(name: args[:principal].presence || "jenner")
        row = Sentinel.decide!(SentinelRequest.find(args[:id]), decision: args[:decision], decider: decider, rationale: ENV["RATIONALE"],
                               fabricated: ENV["FABRICATED"] == "1")
        puts "#{row.id}: #{row.status}#{row.error && " (#{row.error})"}"
      end
    end
  end
end

namespace :hob do
  namespace :surface do
    desc "Register the capabilities a surface offers the sentinel (SENTINEL.md) from its manifest at /hob/capabilities, " \
         "and hand it the secret hob signs deliveries with. bin/rails \"hob:surface:register[mise,https://mise.example.com]\" " \
         "APP=<coolify app uuid> (RESTART=0 to skip the restart; no APP prints the secret once, for you to set as HOB_WEBHOOK_SECRET; " \
         "OWNER=<person> makes a new installation personal: only that person reaches it; TYPE=<plugin type> registers an app " \
         "under a namespace of its own, e.g. hob:surface:register[contacts-house,...] TYPE=contacts)"
    task :register, [ :surface, :url ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:surface:register[surface,url]\" APP=<coolify app uuid>" if args[:surface].blank? || args[:url].blank?

      owner = ENV["OWNER"].presence && (Principal.find_by(name: ENV["OWNER"]) || abort("no principal #{ENV['OWNER']}"))
      result = SurfaceCapabilities.new.register(surface: args[:surface], url: args[:url], type: ENV["TYPE"].presence,
                                                app: ENV["APP"].presence, restart: ENV["RESTART"] != "0",
                                                secret: ENV["SECRET"].presence, owner: owner)
      puts "#{result.surface}: #{result.created} capability(ies) registered, #{result.updated} updated, #{result.disabled} disabled"
      puts "a personal installation: only #{result.plugin.owner.name} reaches it, and no agent does yet" if result.plugin.personal?
      surface_secret_report(result)
      surface_suspended_report(result)
      surface_listing(result.surface)
      puts "then let agents at them: bin/rails \"hob:sentinel:policy[marley,#{result.surface}.*,review]\" (README.md has a set)"
    end

    desc "Re-read a registered surface's manifest and follow it, without touching its secret or restarting it. " \
         "What it adds waits for a person: bin/rails \"hob:surface:refresh[mise]\" (ACCEPT=1 accepts what is new, as register does)"
    task :refresh, [ :surface ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:surface:refresh[surface]\"" if args[:surface].blank?

      result = SurfaceCapabilities.new.refresh(surface: args[:surface])
      puts "#{result.surface}: #{result.created} new, #{result.updated} updated, #{result.disabled} disabled " \
           "(#{result.signed ? 'signed manifest' : 'unsigned manifest, trusted on its HTTPS origin'})"
      if ENV["ACCEPT"] == "1"
        result.proposed.each { |name| Capability.find_by!(name: name).accept! }
        puts "accepted #{result.proposed.join(', ')}" if result.proposed.any?
      elsif result.proposed.any?
        puts "waiting for you to accept (nothing reaches them until then):"
        result.proposed.each { |name| puts "  bin/rails \"hob:capabilities:accept[#{name}]\"" }
      end
      surface_suspended_report(result)
      surface_listing(result.surface)
    end

    desc "Rotate the secret a surface's deliveries are signed with: the old one keeps signing alongside it for " \
         "an hour. bin/rails \"hob:surface:rotate[mise]\" APP=<coolify app uuid> (RESTART=0 to skip the restart)"
    task :rotate, [ :surface ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:surface:rotate[surface]\" APP=<coolify app uuid>" if args[:surface].blank?

      result = SurfaceCapabilities.new.rotate(surface: args[:surface], app: ENV["APP"].presence,
                                              restart: ENV["RESTART"] != "0", secret: ENV["SECRET"].presence)
      overlap = if result.plugin.signed? then "until #{result.surface}'s signed manifest says it holds the new one"
      else "until #{SurfaceCapabilities::ROTATION_OVERLAP.from_now.to_fs(:short)}"
      end
      puts "#{result.surface}: secret and plugin key rotated; the old secret signs too #{overlap}, " \
           "and the old key verifies until a manifest signed with the new one arrives"
      surface_secret_report(result)
    end

    desc "Quarantine a surface: every capability it offers is refused, whoever asks, until it is released. " \
         "bin/rails \"hob:surface:quarantine[mise]\" REASON=\"answering garbage\""
    task :quarantine, [ :surface ] => :environment do |_task, args|
      plugin = Plugin.find_by(namespace: args[:surface].to_s) || abort("no surface #{args[:surface].inspect} is registered")
      abort "say why: REASON=..." if ENV["REASON"].blank?

      plugin.quarantine!(reason: ENV["REASON"])
      puts "#{plugin.namespace} quarantined: #{plugin.capabilities.count} capability(ies) refused until bin/rails \"hob:surface:release[#{plugin.namespace}]\""
    end

    desc "Release a quarantined surface: bin/rails \"hob:surface:release[mise]\""
    task :release, [ :surface ] => :environment do |_task, args|
      plugin = Plugin.find_by(namespace: args[:surface].to_s) || abort("no surface #{args[:surface].inspect} is registered")
      abort "#{plugin.namespace} is not quarantined" unless plugin.quarantined?

      plugin.release!
      puts "#{plugin.namespace} released"
    end

    desc "Let a surface leave news in an agent's inbox, or stop it (SENTINEL.md, \"News from a surface\"): " \
         "bin/rails \"hob:surface:inbox[kat,meluzina,open]\"; open|closed; no state shows it; no agent lists the surface's"
    task :inbox, [ :surface, :agent, :state ] => :environment do |_task, args|
      plugin = Plugin.find_by(namespace: args[:surface].to_s) || abort("no surface #{args[:surface].inspect} is registered")
      if args[:agent].blank?
        names = plugin.correspondents.joins(:agent).pluck("principals.name").sort
        puts names.any? ? names.join("\n") : "#{plugin.namespace} may message nobody"
        next
      end

      agent = Principal.agents.find_by(name: args[:agent]) || abort("no agent #{args[:agent].inspect} is registered")
      case args[:state]
      when "open" then plugin.correspondents.find_or_create_by!(agent: agent)
      when "closed" then plugin.correspondents.where(agent: agent).destroy_all
      when nil, "" then nil
      else abort "state must be open or closed, got #{args[:state].inspect}"
      end
      open = plugin.correspondents.exists?(agent: agent)
      puts "#{plugin.namespace} #{open ? 'may' : 'may not'} message #{agent.name}"
      next unless open

      tier = Capability.find_by(name: SurfaceMessages::CAPABILITY)&.realm
      if (problem = plugin.unavailable_to(agent))
        puts "but it cannot now: #{problem}"
      elsif !plugin.signed?
        puts "but it cannot until it signs its manifest"
      elsif tier && !agent.takes_messages_from?(tier)
        puts "but #{agent.name} is cleared above #{tier} and takes no messages from it: bin/rails \"hob:inbox[#{agent.name},open]\""
      end
    end

    desc "List the registered surfaces (plugin installations): bin/rails hob:surface:list"
    task list: :environment do
      plugins = Plugin.includes(:principal, :owner).order(:namespace)
      puts "no surfaces registered" if plugins.empty?
      plugins.each do |plugin|
        state = plugin.quarantined? ? "quarantined: #{plugin.principal.capabilities_freeze_reason}" : "active"
        state += plugin.signed? ? ", signs its manifest since #{plugin.signed_since.to_fs(:short)}" : ", unsigned"
        state += ", waiting for its new key" if plugin.key.present? && plugin.key_confirmed_at.nil?
        type = plugin.plugin_type == plugin.namespace ? "" : " (#{plugin.plugin_type})"
        puts "#{(plugin.namespace + type).ljust(16)} #{(plugin.owner ? "#{plugin.owner.name}'s" : 'household').ljust(12)} " \
             "#{plugin.capabilities.count} capability(ies)  #{plugin.base_url}  #{state}"
      end
    end

    desc "List the capabilities registered for a surface: bin/rails \"hob:surface:capabilities[mise]\""
    task :capabilities, [ :surface ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:surface:capabilities[surface]\"" if args[:surface].blank?

      caps = SurfaceCapabilities.registered(args[:surface])
      puts "nothing registered for #{args[:surface]}; bin/rails \"hob:surface:register[#{args[:surface]},url]\"" if caps.empty?
      caps.each do |cap|
        requests = cap.sentinel_requests.count
        state = if !cap.accepted? then "proposed"
        elsif cap.enabled then "enabled "
        else "disabled"
        end
        puts "#{cap.name.ljust(30)} #{cap.kind.ljust(5)} #{cap.realm.ljust(10)} #{state} " \
             "#{requests} request(s)  #{cap.config['url']}"
      end
    end

    def surface_secret_report(result)
      names = [ SurfaceCapabilities::SECRET_ENV, SurfaceCapabilities::KEY_ENV, SurfaceCapabilities::ID_ENV, SurfaceCapabilities::URL_ENV ]
      if result.pushed
        puts "#{names.join(', ')} set on #{ENV['APP']}; #{result.restarted ? 'restart queued' : 'not restarted'}"
      else
        env = SurfaceCapabilities.env(result.plugin, result.secret, result.plugin_key)
        puts "set on the surface (shown once):"
        env.each { |name, value| puts "  #{name}=#{value}" }
      end
    end

    def surface_suspended_report(result)
      result.suspended.each do |name, why|
        puts "suspended #{name}: #{why}"
        puts "  once it serves the accepted contract again: bin/rails \"hob:capabilities:resume[#{name}]\""
      end
      puts "resumed #{result.resumed.join(', ')}" if result.resumed.any?
    end

    def surface_listing(surface)
      SurfaceCapabilities.registered(surface).each do |cap|
        state = if cap.suspended? then "suspended"
        elsif !cap.accepted? then "waiting to be accepted"
        elsif !cap.enabled then "disabled"
        end
        remote = cap.remote_name && cap.remote_name != cap.name ? "  (its #{cap.remote_name})" : ""
        puts "  #{cap.name.ljust(30)} #{cap.kind.ljust(5)} #{cap.realm.ljust(10)} #{state}#{remote}"
      end
    end
  end
end

namespace :hob do
  namespace :capabilities do
    desc "Upsert the Capability rows for the native handlers in code (runs at boot; a merged forge PR lands here)"
    task sync: :environment do
      Clearance.with("intimate") do
        rows = Sentinel::Native.sync!
        puts "#{rows.size} native capabilities in sync: #{rows.map(&:name).join(', ')}"
      end
    end

    desc "List the capabilities surfaces proposed that nobody has accepted yet (PLUGINS.md): bin/rails hob:capabilities:unaccepted"
    task unaccepted: :environment do
      Clearance.with("intimate") do
        caps = Capability.unaccepted.order(:name)
        puts "nothing waiting to be accepted" if caps.empty?
        caps.each { |cap| capability_proposal(cap) }
      end
    end

    desc "Accept a capability a surface proposed, confirming or changing its realm and kind, and enable it: " \
         "bin/rails \"hob:capabilities:accept[mise.pantry.scan,realm=proposed,kind=proposed]\" BY=jenner"
    task :accept, [ :name, :realm, :kind ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:capabilities:accept[name,realm,kind]\" BY=<person>" if args[:name].blank?

      cap = Capability.find_by(name: args[:name]) || abort("no capability #{args[:name]}")
      by = ENV["BY"].presence && (Principal.find_by(name: ENV["BY"]) || abort("no principal #{ENV['BY']}"))
      Clearance.with("intimate") do
        capability_proposal(cap)
        cap.accept!(by: by, realm: args[:realm], kind: args[:kind])
      end
      puts "accepted #{cap.name}: #{cap.kind}, #{cap.realm}#{by ? ", by #{by.name}" : ''}"
    rescue Capability::Error, ActiveRecord::RecordInvalid => e
      abort e.message
    end

    desc "Resume a capability a refresh suspended for breaking its contract (PLUGINS.md, section 7): hob reads the " \
         "plugin's manifest again and resumes it only if it serves a contract the accepted one still holds for. " \
         "bin/rails \"hob:capabilities:resume[mise.recipes,realm=household's,kind=household's]\" BY=jenner"
    task :resume, [ :name, :realm, :kind ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:capabilities:resume[name,realm,kind]\" BY=<person>" if args[:name].blank?

      cap = Capability.find_by(name: args[:name]) || abort("no capability #{args[:name]}")
      by = ENV["BY"].presence && (Principal.find_by(name: ENV["BY"]) || abort("no principal #{ENV['BY']}"))
      puts "#{cap.name} is suspended: #{cap.suspended_reason}" if cap.suspended?
      Clearance.with("intimate") do
        capability_proposal(cap)
        SurfaceCapabilities.new.resume(name: cap.name, by: by, realm: args[:realm], kind: args[:kind])
      end
      cap.reload
      puts "resumed #{cap.name}: #{cap.kind}, #{cap.realm}, contract revision #{cap.contract_revision}"
    rescue SurfaceCapabilities::Error, ActiveRecord::RecordInvalid => e
      abort e.message
    end

    def capability_proposal(cap)
      from = cap.plugin ? "#{cap.plugin.namespace}#{", #{cap.plugin.owner.name}'s" if cap.plugin.personal?}" : cap.config["surface"] || cap.venue
      puts "#{cap.name} (#{from}) proposes #{cap.kind}, #{cap.realm}: #{cap.description}"
      puts "  input: #{JSON.generate(cap.input_schema)}"
      rules = cap.reaching_rules
      puts "  no rule reaches it yet" if rules.empty?
      rules.each { |rule| puts "  rule: #{rule.principal&.name || 'every agent'} #{rule.capability} #{rule.effect}" }
      cap.waiting_petitions.each { |p| puts "  grants petition #{p.id} (#{p.principal.name}, #{p.effect || 'confirm'})" }
    end
  end

  namespace :forge do
    desc "Set up the forge worker (SENTINEL.md): the principal build missions go to, and its key, shown once. " \
         "bin/rails \"hob:forge:setup[forge]\" (re-running rotates the key)"
    task :setup, [ :name ] => :environment do |_task, args|
      name = args[:name].presence || ENV.fetch("HOB_FORGE_PRINCIPAL", "forge")
      forge = Principal.find_or_create_by!(name: name) { |p| p.kind = "worker"; p.max_clearance = "intimate" }
      abort "#{forge.name} is a #{forge.kind}, not a worker" unless forge.kind == "worker"

      token = ApiKey.issue!(principal: forge, surface: name, default_clearance: "intimate")
      rotated = forge.api_keys.where(surface: name).where.not(token_digest: ApiKey.digest(token)).destroy_all.size
      puts "#{forge.name}: worker key (shown once): #{token}"
      puts "rotated #{rotated} old key(s). For the forge service (Dockerfile.forge): HOB_URL= HOB_KEY=<key> CODER_URL= CODER_SESSION_TOKEN= bin/forge --coder"
    end
  end
end

namespace :hob do
  desc "Set a model's price in USD per million tokens and reprice the ledger. " \
       "bin/rails \"hob:price[claude-opus-5,5,25]\" CACHE_READ= CACHE_WRITE= NOTE='Anthropic list 2026-06' FROM=2026-06-01 REPRICE=0"
  task :price, [ :model, :input, :output ] => :environment do |_task, args|
    abort "usage: bin/rails \"hob:price[model,input_per_million,output_per_million]\"" if args[:output].blank?

    row = ModelPrice.set!(model: args[:model], input: args[:input].to_d, output: args[:output].to_d,
                          cache_read: ENV["CACHE_READ"].presence&.to_d, cache_write: ENV["CACHE_WRITE"].presence&.to_d,
                          note: ENV["NOTE"].presence, effective_from: ENV["FROM"].presence, reprice: ENV["REPRICE"] != "0")
    puts "#{row.model}: in $#{row.input.to_f} out $#{row.output.to_f} cache read $#{row.cache_read.to_f} write $#{row.cache_write.to_f}" \
         " per million; repriced #{row.repriced} ledger row(s)"
  end

  desc "List model prices and the models the ledger has seen without one"
  task prices: :environment do
    ModelPrice.order(:model).each do |p|
      puts "#{p.model.ljust(32)} in $#{format('%6.2f', p.input)}  out $#{format('%6.2f', p.output)}  cache $#{format('%.3f', p.cache_read)}/$#{format('%.3f', p.cache_write)}" \
           "#{p.note && "  (#{p.note}#{p.effective_from && ", from #{p.effective_from}"})"}"
    end
    unpriced = ModelPrice.unpriced_models
    puts unpriced.empty? ? "every model in the ledger is priced" : "unpriced in the ledger: #{unpriced.join(', ')}"
  end
end

namespace :hob do
  namespace :todos do
    desc "Register (or update) a todo backend (TODOS.md): where somebody's todos live. " \
         "bin/rails \"hob:todos:backend[jenner-omnifocus,omnifocus,http://mini.tailnet.ts.net:8377,personal]\" KEY_ENV=TALLY_KEY " \
         "(or KEY=<the key itself>) OWNER=jenner PRIMARY=1 ADDR=100.64.0.7 ENABLED=0"
    task :backend, [ :name, :kind, :url, :realm ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:todos:backend[name,kind=omnifocus,url,realm=personal]\" KEY_ENV= | KEY=" if args[:name].blank?

      Clearance.with("intimate") do
        row = TodoBackend.find_or_initialize_by(name: args[:name])
        row.kind = args[:kind].presence || row.kind || "omnifocus"
        row.realm = args[:realm].presence || row.realm || "personal"
        row.principal = Principal.find_by!(name: ENV["OWNER"]) if ENV["OWNER"].present?
        row.principal ||= Principal.find_by!(name: "jenner")
        config = row.config.dup
        config["url"] = args[:url] if args[:url].present?
        config = config.except("key", "key_env").merge("key_env" => ENV["KEY_ENV"]) if ENV["KEY_ENV"].present?
        config = config.except("key", "key_env").merge("key" => ENV["KEY"]) if ENV["KEY"].present?
        config["addr"] = ENV["ADDR"].presence if ENV.key?("ADDR")
        row.config = config.compact
        row.primary = ENV["PRIMARY"] == "1" if ENV.key?("PRIMARY")
        row.enabled = ENV["ENABLED"] != "0" if ENV.key?("ENABLED")
        created = row.new_record?
        row.save!
        puts "#{row.name}: #{created ? 'registered' : 'updated'}; #{row.kind} at #{row.url}, realm #{row.realm}, owner #{row.principal.name}" \
             "#{row.primary? ? ', primary' : ''}#{row.enabled? ? '' : ', disabled'}; " \
             "key #{row.config['key_env'].present? ? "from #{row.config['key_env']}#{row.key.blank? ? ' (not set in this environment)' : ''}" : 'stored in the row'}"
        puts "check it: bin/rails \"hob:todos:check[#{row.name}]\""
      end
    end

    desc "List todo backends and whether each answers"
    task backends: :environment do
      Clearance.with("intimate") do
        rows = TodoBackend.includes(:principal).order(:name)
        puts "no todo backends; bin/rails \"hob:todos:backend[name,omnifocus,url,realm]\" KEY_ENV=" if rows.empty?
        rows.each do |row|
          state = "disabled" unless row.enabled?
          state ||= begin
            row.adapter.check && "reachable"
          rescue Todos::Error => e
            "unreachable: #{e.message}"
          end
          puts "#{row.name.ljust(24)} #{row.kind.ljust(10)} #{row.realm.ljust(10)} #{row.principal.name.ljust(10)} " \
               "#{row.primary? ? 'primary' : '       '}  #{row.url}  #{state}"
        end
      end
    end

    desc "Ask one todo backend how it is: bin/rails \"hob:todos:check[jenner-omnifocus]\""
    task :check, [ :name ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:todos:check[name]\"" if args[:name].blank?

      Clearance.with("intimate") do
        row = TodoBackend.find_by!(name: args[:name])
        begin
          status = row.adapter.check
          puts "#{row.name}: reachable at #{row.url}"
          status.except("reachable").each { |name, value| puts "  #{name}: #{value.is_a?(String) ? value : value.to_json}" }
        rescue Todos::Error => e
          abort "#{row.name}: #{e.class.name.demodulize.downcase}: #{e.message}"
        end
      end
    end
  end
end

# Budgets (BUDGET.md): where the household's books are kept.
namespace :hob do
  namespace :budget do
    desc "List the YNAB plans a token can see, to choose one for hob:budget:backend: bin/rails hob:budget:plans KEY_ENV=YNAB_TOKEN"
    task plans: :environment do
      key = ENV[ENV["KEY_ENV"].presence || "YNAB_TOKEN"]
      abort "usage: bin/rails hob:budget:plans KEY_ENV=YNAB_TOKEN (the env var holding a YNAB personal access token)" if key.blank?

      begin
        Budgets::Backends::Ynab.plans(key).each do |plan|
          puts "#{plan['id']}  #{plan['name'].to_s.ljust(28)} #{plan['currency'].to_s.ljust(4)} last modified #{plan['last_modified_on']}"
        end
      rescue Budgets::Error => e
        abort "#{e.class.name.demodulize.downcase}: #{e.message}"
      end
    end

    desc "Register (or update) a budget backend (BUDGET.md): where somebody's budget is kept. " \
         "bin/rails \"hob:budget:backend[house-ynab,ynab,<plan id>,household]\" KEY_ENV=YNAB_TOKEN " \
         "(or KEY=<the token itself>) OWNER=jenner TIME_ZONE=America/Los_Angeles ENABLED=0"
    task :backend, [ :name, :kind, :plan, :realm ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:budget:backend[name,kind=ynab,plan,realm=personal]\" KEY_ENV= | KEY=" if args[:name].blank?

      Clearance.with("intimate") do
        row = BudgetBackend.find_or_initialize_by(name: args[:name])
        row.kind = args[:kind].presence || row.kind || "ynab"
        row.realm = args[:realm].presence || row.realm || "personal"
        row.principal = Principal.find_by!(name: ENV["OWNER"]) if ENV["OWNER"].present?
        row.principal ||= Principal.find_by!(name: "jenner")
        config = row.config.dup
        config["plan"] = args[:plan] if args[:plan].present?
        config = config.except("key", "key_env").merge("key_env" => ENV["KEY_ENV"]) if ENV["KEY_ENV"].present?
        config = config.except("key", "key_env").merge("key" => ENV["KEY"]) if ENV["KEY"].present?
        config["time_zone"] = ENV["TIME_ZONE"].presence if ENV.key?("TIME_ZONE")
        row.config = config.compact
        row.enabled = ENV["ENABLED"] != "0" if ENV.key?("ENABLED")
        created = row.new_record?
        row.save!
        puts "#{row.name}: #{created ? 'registered' : 'updated'}; #{row.kind} plan #{row.config['plan']}, realm #{row.realm}, " \
             "owner #{row.principal.name}, today in #{row.time_zone.name}#{row.enabled? ? '' : ', disabled'}; " \
             "key #{row.config['key_env'].present? ? "from #{row.config['key_env']}#{row.key.blank? ? ' (not set in this environment)' : ''}" : 'stored in the row'}"
        puts "check it: bin/rails \"hob:budget:check[#{row.name}]\""
      end
    end

    desc "List budget backends and whether each answers"
    task backends: :environment do
      Clearance.with("intimate") do
        rows = BudgetBackend.includes(:principal).order(:name)
        puts "no budget backends; bin/rails \"hob:budget:backend[name,ynab,plan,realm]\" KEY_ENV=" if rows.empty?
        rows.each do |row|
          state = "disabled" unless row.enabled?
          state ||= begin
            row.adapter.check && "reachable"
          rescue Budgets::Error => e
            "unreachable: #{e.message}"
          end
          puts "#{row.name.ljust(24)} #{row.kind.ljust(10)} #{row.realm.ljust(10)} #{row.principal.name.ljust(10)} #{row.config['plan']}  #{state}"
        end
      end
    end

    desc "Ask one budget backend how it is: bin/rails \"hob:budget:check[house-ynab]\""
    task :check, [ :name ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:budget:check[name]\"" if args[:name].blank?

      Clearance.with("intimate") do
        row = BudgetBackend.find_by!(name: args[:name])
        begin
          status = row.adapter.check
          puts "#{row.name}: reachable"
          status.except("reachable").each { |name, value| puts "  #{name}: #{value.is_a?(String) ? value : value.to_json}" }
        rescue Budgets::Error => e
          abort "#{row.name}: #{e.class.name.demodulize.downcase}: #{e.message}"
        end
      end
    end
  end
end

# The ward (WARD.md): the household's security watch.
namespace :hob do
  namespace :ward do
    desc "Set up the ward worker: the principal that posts reports and leases ward.audit missions, and its key, shown once. " \
         "bin/rails \"hob:ward:setup[ward]\" (re-running rotates the key)"
    task :setup, [ :name ] => :environment do |_task, args|
      name = args[:name].presence || ENV.fetch("HOB_WARD_PRINCIPAL", "ward")
      ward = Principal.find_or_create_by!(name: name) { |p| p.kind = "worker"; p.max_clearance = "personal" }
      abort "#{ward.name} is a #{ward.kind}, not a worker" unless ward.kind == "worker"

      token = ApiKey.issue!(principal: ward, surface: name, default_clearance: "personal")
      rotated = ward.api_keys.where(surface: name).where.not(token_digest: ApiKey.digest(token)).destroy_all.size
      check = WardCheck.find_or_create_by!(slug: "exposure") do |c|
        c.description = "infra security/audit.py: Coolify inventory, routes, Authelia gates, full TCP exposure"
      end
      schedule = Clearance.with("intimate") { Ward.schedule!(check, worker: ward, cron: ENV.fetch("CRON", "0 4 * * 1")) }
      puts "#{ward.name}: worker key (shown once): #{token}"
      puts "rotated #{rotated} old key(s). Checks: #{WardCheck.order(:slug).pluck(:slug).join(', ')}; " \
           "#{schedule.name} fires #{schedule.cron} (#{schedule.time_zone}), next #{schedule.next_fire_at&.utc&.iso8601}"
      puts "On the runner: HOB_URL=https://... HOB_KEY=<key> COOLIFY_BASE_URL= COOLIFY_API_TOKEN=<read-only> python3 security/ward.py work"
    end

    desc "Run a check on hob's clock: a ward.audit mission for the worker on a cron line. " \
         "bin/rails \"hob:ward:schedule[exposure]\" CRON='0 4 * * 1' TZ_NAME=America/Los_Angeles (the worker then runs `work` without --every)"
    task :schedule, [ :slug ] => :environment do |_task, args|
      check = WardCheck.find(args[:slug].presence || "exposure")
      worker = Principal.find_by!(name: ENV.fetch("HOB_WARD_PRINCIPAL", "ward"), kind: "worker")
      Clearance.with("intimate") do
        schedule = Ward.schedule!(check, worker: worker, cron: ENV.fetch("CRON", "0 4 * * 1"),
                                  time_zone: ENV["TZ_NAME"].presence || ENV.fetch("HOB_TIME_ZONE", "Etc/UTC"))
        puts "#{schedule.name}: #{schedule.cron} (#{schedule.time_zone}) → #{worker.name}, next #{schedule.next_fire_at&.utc&.iso8601 || 'never (disabled)'}"
      end
    end

    desc "Register or retune a check. bin/rails \"hob:ward:check[exposure,7,1]\" (slug, interval days, grace days) DESCRIPTION= ENABLED=0|1"
    task :check, [ :slug, :interval_days, :grace_days ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:ward:check[slug,interval_days,grace_days]\"" if args[:slug].blank?

      check = WardCheck.find_or_initialize_by(slug: args[:slug])
      check.interval_seconds = (args[:interval_days].to_f * 86_400).to_i if args[:interval_days].present?
      check.grace_seconds = (args[:grace_days].to_f * 86_400).to_i if args[:grace_days].present?
      check.description = ENV["DESCRIPTION"] if ENV.key?("DESCRIPTION")
      check.enabled = ENV["ENABLED"] != "0" if ENV.key?("ENABLED")
      check.save!
      puts "#{check.slug}: every #{check.interval_seconds}s, grace #{check.grace_seconds}s, #{check.enabled? ? 'enabled' : 'disabled'}"
    end

    desc "The ward's picture: checks, staleness, open and acknowledged findings, the latest triage"
    task status: :environment do
      Clearance.with("intimate") do
        status = Ward.status
        status["checks"].each do |c|
          last = c["last_run"]
          puts "#{c['slug'].ljust(12)} #{c['stale'] ? 'STALE  ' : 'ok     '} last complete #{c['last_completed_at'] || 'never'}; " \
               "#{last ? "last run #{last['at']} exit #{last['exit_code'].inspect} (#{last['summary']})" : 'no runs'}; " \
               "open #{c['open']}, acknowledged #{c['acknowledged']}"
        end
        puts "checks: none registered (bin/rails \"hob:ward:check[exposure,7,1]\")" if status["checks"].empty?
        puts "\nopen:"
        puts "  (none)" if status["open"].empty?
        status["open"].each { |f| puts "  #{f['id']}  [#{f['level'].upcase}] #{f['message']}  (#{f['occurrences']}×, since #{f['first_seen_at']})" }
        puts "\nacknowledged:"
        puts "  (none)" if status["acknowledged"].empty?
        status["acknowledged"].each { |f| puts "  #{f['id']}  [#{f['level'].upcase}] #{f['message']}  — #{f['acknowledged_by']}: #{f['ack_note']}#{f['ack_until'] && " until #{f['ack_until']}"}" }
        if (t = status["triage"])
          puts "\nlatest triage (#{t['at']}, run #{t['run']}): #{t['severity']} — #{t['headline']}"
          puts "  #{t['summary']}" if t["summary"]
          Array(t["next_steps"]).each_with_index { |s, i| puts "  #{i + 1}. #{s}" }
          puts "  error: #{t['error']}" if t["error"]
        end
      end
    end

    desc "List findings by state. bin/rails \"hob:ward:findings[open|acknowledged|resolved|all]\" CHECK="
    task :findings, [ :state ] => :environment do |_task, args|
      Clearance.with("intimate") do
        Ward::Sweep.call
        rows = WardFinding.in_state(args[:state].presence || "open").by_severity
        rows = rows.where(check_slug: ENV["CHECK"]) if ENV["CHECK"].present?
        puts "no findings" if rows.empty?
        rows.each do |f|
          puts "#{f.id}  #{f.state.ljust(12)} [#{f.level.upcase}] #{f.check_slug}: #{f.message}"
          puts "  first #{f.first_seen_at.utc.iso8601}, last #{f.last_seen_at.utc.iso8601}, #{f.occurrences}×#{f.resolved_at && ", resolved #{f.resolved_at.utc.iso8601}"}"
          puts "  acknowledged by #{f.acknowledged_by&.name}: #{f.ack_note}#{f.ack_until && " until #{f.ack_until.utc.iso8601}"}" if f.acknowledged_at
        end
      end
    end

    desc "Acknowledge a finding as a person. bin/rails \"hob:ward:ack[<id>,jenner]\" NOTE='reviewed: intentional' UNTIL=2026-12-01"
    task :ack, [ :id, :principal ] => :environment do |_task, args|
      Clearance.with("intimate") do
        person = Principal.find_by!(name: args[:principal].presence || ENV.fetch("HOB_PERSON", "jenner"))
        abort "#{person.name} is not a person" unless person.trusted?
        finding = WardFinding.find(args[:id])
        finding.acknowledge!(by: person, note: ENV["NOTE"], until_at: ENV["UNTIL"].presence && Time.zone.parse(ENV["UNTIL"]))
        puts "#{finding.id} acknowledged by #{person.name}#{finding.ack_until && " until #{finding.ack_until.utc.iso8601}"}: #{finding.message}"
      end
    end

    desc "Withdraw an acknowledgement. bin/rails \"hob:ward:unack[<id>]\""
    task :unack, [ :id ] => :environment do |_task, args|
      finding = WardFinding.find(args[:id])
      finding.unacknowledge!
      puts "#{finding.id} is open again: #{finding.message}"
    end

    desc "Attach a note to a subject (a host, a resource, a check). bin/rails \"hob:ward:note[vaultwarden,jenner]\" BODY='...'"
    task :note, [ :subject, :principal ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:ward:note[subject,person]\" BODY='...'" if args[:subject].blank? || ENV["BODY"].blank?

      person = Principal.find_by!(name: args[:principal].presence || ENV.fetch("HOB_PERSON", "jenner"))
      note = WardNote.create!(subject: args[:subject], body: ENV["BODY"], author: person)
      puts "#{note.id} on #{note.subject}: #{note.body}"
    end

    desc "List notes. bin/rails \"hob:ward:notes[subject]\""
    task :notes, [ :subject ] => :environment do |_task, args|
      rows = WardNote.recent
      rows = rows.about(args[:subject]) if args[:subject].present?
      puts "no notes" if rows.empty?
      rows.each { |n| puts "#{n.created_at.utc.to_date}  #{n.subject}  (#{n.author&.name}): #{n.body}" }
    end

    desc "List runs. bin/rails \"hob:ward:runs[exposure,20]\""
    task :runs, [ :check, :limit ] => :environment do |_task, args|
      rows = WardRun.recent.limit((args[:limit].presence || 20).to_i)
      rows = rows.where(check_slug: args[:check]) if args[:check].present?
      puts "no runs" if rows.empty?
      rows.each do |r|
        puts "#{r.id}  #{r.created_at.utc.iso8601}  #{r.mechanical_summary}#{r.triage_headline && "  → #{r.triage['severity']}: #{r.triage_headline}"}"
      end
    end

    desc "The ward's clock: raise stale checks, expire acknowledgements, triage what changed, then the threats' upkeep " \
         "(inventory, resolver). WardSweepJob runs it hourly; this is by hand."
    task sweep: :environment do
      Clearance.with("intimate") do
        Current.set(surface: Ward::SURFACE) do
          run = Ward::Sweep.call
          puts run ? "sweep: #{run.mechanical_summary}" : "sweep: nothing changed"
          upkeep = Ward.threat_upkeep!
          puts "inventory: #{upkeep['inventory'].to_json}" if upkeep["inventory"]
          upkeep["threats"].each { |id, what| puts "threat #{id}: #{what}" }
        end
      end
    end

    # Threats (THREATS.md): what the ward is told, and a person's decisions on them.
    namespace :threat do
      ward_person = lambda do
        person = Principal.find_by!(name: ENV.fetch("HOB_PERSON", "jenner"))
        abort "#{person.name} is not a person" unless person.trusted?
        person
      end
      ward_threat = lambda do |id|
        abort "usage: give the threat's id (bin/rails hob:ward:threat:list)" if id.blank?
        WardThreat.find(id)
      end
      ward_print = lambda do |threat|
        puts "#{threat.id}  #{threat.kind}  #{threat.status}  #{threat.assessed_severity || '-'}#{" (#{threat.confidence})" if threat.confidence}  #{threat.title}"
        puts "  cves: #{threat.cve_ids.join(', ')}" if threat.cve_ids.any?
        puts "  component: #{threat.component}, fixed: #{threat.fixed_versions.map { |b, v| "#{b}→#{v}" }.join(', ').presence || 'unknown'}" if threat.component
        puts "  actor: #{threat.actor}#{" on #{threat.target}" if threat.target}, window until #{threat.expires_at&.utc&.iso8601}" if threat.actor?
        threat.affected.each { |a| puts "  - #{[ a['name'], a['component'], a['version'], a['verdict'], a['exposure'], a['why'], a['disagreement'] ].compact.join(' · ')}" }
        threat.gotchas.each_with_index { |g, i| puts "  gotcha #{i}: #{g['text']}#{g['satisfied_at'] ? " ✓ #{g['satisfied_by']}: #{g['evidence']}" : ' (open)'}" }
        threat.pending_proposals.each { |p| puts "  proposal #{p['id']} (tier #{p['tier'] || 'person'}): #{p['title']} — #{p['detail']} [blast radius: #{p['blast_radius']}]" }
        puts "  upstream: #{threat.upstream.to_json}" if threat.upstream
        puts "  resolution: #{threat.resolution['criteria']} (#{threat.resolution['verified_by']}, #{threat.resolution['resolved_at']})" if threat.resolution
        puts "  accepted by #{threat.accepted_by&.name}: #{threat.accepted_reason}; review #{threat.review_at&.utc&.to_date}" if threat.status == "accepted_risk"
      end

      desc "List threats. bin/rails \"hob:ward:threat:list[open|closed|all|<status>]\""
      task :list, [ :state ] => :environment do |_task, args|
        rows = WardThreat.in_state(args[:state]).by_severity
        puts "no threats" if rows.empty?
        rows.each { |t| puts "#{t.id}  #{t.status.ljust(17)} #{(t.assessed_severity || '-').ljust(8)} #{t.kind.ljust(8)} #{t.title}" }
      end

      desc "One threat and its history. bin/rails \"hob:ward:threat:show[<id>]\""
      task :show, [ :id ] => :environment do |_task, args|
        threat = ward_threat.call(args[:id])
        ward_print.call(threat)
        puts "\nhistory:"
        threat.events.includes(:principal).each do |e|
          puts "  #{e.created_at.utc.iso8601}  #{e.kind.ljust(10)} #{e.principal&.name || 'ward'}#{" #{e.from_status}→#{e.to_status}" if e.to_status}: #{e.body}"
        end
      end

      desc "Report a threat as a person. bin/rails hob:ward:threat:report KIND=cve TITLE='PHP2Shell RCE in PHP core' " \
           "CVES=CVE-2026-109618,CVE-2026-109619 COMPONENT=php FIXED='8.3=8.3.36,8.4=8.4.27' GOTCHAS='FPM workers restarted after the patch' " \
           "SEVERITY=critical EXPLOITED=1 SOURCE='https://...'  ·  KIND=actor ACTOR=handle TARGET=hob WINDOW_DAYS=7"
      task report: :environment do
        Clearance.with("intimate") do
          Current.set(surface: Ward::SURFACE) do
            fixed = ENV["FIXED"].to_s.split(",").to_h { |pair| pair.split("=", 2).map(&:strip) }.compact_blank
            attributes = {
              "kind" => ENV["KIND"], "title" => ENV["TITLE"], "cve_ids" => ENV["CVES"].to_s.split(","), "component" => ENV["COMPONENT"],
              "fixed_versions" => fixed.presence, "gotchas" => ENV["GOTCHAS"].to_s.split("|").presence, "claimed_severity" => ENV["SEVERITY"],
              "exploited" => ENV["EXPLOITED"] == "1" || nil, "source" => ENV["SOURCE"].presence && { "ref" => ENV["SOURCE"] },
              "actor" => ENV["ACTOR"], "target" => ENV["TARGET"], "window_days" => ENV["WINDOW_DAYS"]
            }.compact_blank
            threat, merged = Ward::Threats.report!(attributes, by: ward_person.call)
            puts merged ? "merged into an open threat:" : "reported:"
            ward_print.call(threat)
          end
        end
      rescue Ward::Invalid => e
        abort e.message
      end

      desc "Add a note to a threat. bin/rails \"hob:ward:threat:note[<id>]\" BODY='...' EVIDENCE= INDICATOR=1"
      task :note, [ :id ] => :environment do |_task, args|
        Clearance.with("intimate") do
          threat = ward_threat.call(args[:id])
          Ward::Threats.note!(threat, body: ENV["BODY"], by: ward_person.call, evidence: ENV["EVIDENCE"], indicator: ENV["INDICATOR"] == "1")
          puts "#{threat.id}: noted"
        end
      end

      desc "Match a threat against the inventory again. bin/rails \"hob:ward:threat:retriage[<id>]\""
      task :retriage, [ :id ] => :environment do |_task, args|
        Clearance.with("intimate") { ward_print.call(Ward::Threats.triage!(ward_threat.call(args[:id]), by: ward_person.call)) }
      end

      desc "Accept a threat as a known risk. bin/rails \"hob:ward:threat:accept[<id>]\" REASON='...' REVIEW_DAYS=30"
      task :accept, [ :id ] => :environment do |_task, args|
        Clearance.with("intimate") do
          ward_print.call(Ward::Threats.accept_risk!(ward_threat.call(args[:id]), reason: ENV["REASON"], by: ward_person.call, review_days: ENV["REVIEW_DAYS"]))
        end
      end

      desc "End an actor watch early. bin/rails \"hob:ward:threat:standdown[<id>]\" REASON='...'"
      task :standdown, [ :id ] => :environment do |_task, args|
        Clearance.with("intimate") { ward_print.call(Ward::Threats.standdown!(ward_threat.call(args[:id]), reason: ENV["REASON"], by: ward_person.call)) }
      end

      desc "Wait for the fix upstream, and watch for it. bin/rails \"hob:ward:threat:await[<id>]\" SOURCE=github|dockerhub " \
           "REPOSITORY=coollabsio/coolify CURRENT=4.0.0-beta.420 FIXED= POLL_HOURS=6"
      task :await, [ :id ] => :environment do |_task, args|
        Clearance.with("intimate") do
          spec = { "source" => ENV["SOURCE"], "repository" => ENV["REPOSITORY"], "current" => ENV["CURRENT"], "fixed" => ENV["FIXED"], "poll_hours" => ENV["POLL_HOURS"] }
          ward_print.call(Ward::Threats.await_upstream!(ward_threat.call(args[:id]), upstream: spec.compact_blank, by: ward_person.call))
        end
      end

      desc "Keep an actor watch going: another window from now. bin/rails \"hob:ward:threat:extend[<id>,7]\""
      task :extend, [ :id, :days ] => :environment do |_task, args|
        Clearance.with("intimate") { ward_print.call(Ward::Threats.extend!(ward_threat.call(args[:id]), by: ward_person.call, days: args[:days])) }
      end

      desc "Check off a gotcha. bin/rails \"hob:ward:threat:gotcha[<id>,0]\" EVIDENCE='php-fpm restarted 14:02, workers 8.3.36'"
      task :gotcha, [ :id, :index ] => :environment do |_task, args|
        Clearance.with("intimate") do
          threat = ward_threat.call(args[:id])
          Ward::Threats.satisfy!(threat, args[:index], evidence: ENV["EVIDENCE"], by: ward_person.call)
          ward_print.call(threat)
        end
      end

      desc "Confirm or decline what the ward proposed. bin/rails \"hob:ward:threat:decide[<id>,<proposal>,confirm|decline]\" NOTE="
      task :decide, [ :id, :proposal, :decision ] => :environment do |_task, args|
        Clearance.with("intimate") do
          Current.set(surface: Ward::SURFACE) do
            ward_print.call(Ward::Threats.decide!(ward_threat.call(args[:id]), args[:proposal], decision: args[:decision], by: ward_person.call, note: ENV["NOTE"]))
          end
        end
      end
    end

    # The inventory threats are matched against (THREATS.md, "Triage").
    namespace :inventory do
      desc "Pull the inventory from Coolify with the ward's read-only token (HOB_WARD_COOLIFY_TOKEN). bin/rails hob:ward:inventory:sync"
      task sync: :environment do
        puts Ward::Inventory.sync!.to_json
      rescue Ward::Error => e
        abort e.message
      end

      desc "What the ward knows the household runs. bin/rails hob:ward:inventory:assets ALL=1"
      task assets: :environment do
        rows = WardAsset.by_name
        rows = rows.present unless ENV["ALL"] == "1"
        puts "no assets (bin/rails hob:ward:inventory:sync)" if rows.empty?
        rows.each do |a|
          components = a.component_names.map { |c| "#{c} #{a.believed(c).first || '?'}" }.join(", ")
          puts "#{a.name.ljust(24)} #{a.kind.ljust(14)} #{(a.host || '-').ljust(10)} #{(a.effective_exposure || '-').ljust(9)} #{components}#{' (gone)' if a.gone_at}"
        end
      end

      desc "Record what a probe saw. bin/rails \"hob:ward:inventory:observe[coolify,php,8.3.36]\" STARTED_AT= " \
           "SCHEME=ubuntu (a distro's own numbering, as for a kernel)"
      task :observe, [ :asset, :component, :version ] => :environment do |_task, args|
        asset = WardAsset.find_by(ref: args[:asset]) || WardAsset.present.find_by!(name: args[:asset])
        person = Principal.find_by!(name: ENV.fetch("HOB_PERSON", "jenner"))
        observation = asset.observe!(component: args[:component], version: args[:version], source: "person", principal: person,
                                     started_at: ENV["STARTED_AT"].presence && Time.zone.parse(ENV["STARTED_AT"]),
                                     data: { "scheme" => ENV["SCHEME"].to_s.strip.downcase.presence })
        puts "#{asset.name}: #{observation.component} #{observation.version} (#{observation.source}, #{observation.last_seen_at.utc.iso8601})"
      end

      desc "Say what an asset runs or how exposed it is, over what the inventory implies. " \
           "bin/rails \"hob:ward:inventory:declare[coolify]\" COMPONENTS=php,laravel EXPOSURE=public|tailnet|localhost"
      task :declare, [ :asset ] => :environment do |_task, args|
        asset = WardAsset.find_by(ref: args[:asset]) || WardAsset.present.find_by(name: args[:asset]) ||
                WardAsset.create!(ref: "manual:#{args[:asset]}", name: args[:asset], kind: ENV.fetch("KIND", "application"), source: "person",
                                  host: ENV["HOST"], last_seen_at: Time.current)
        declared = asset.declared.dup
        declared["components"] = ENV["COMPONENTS"].split(",").filter_map { |c| WardAsset.component_name(c) } if ENV.key?("COMPONENTS")
        declared["exposure"] = ENV["EXPOSURE"].presence if ENV.key?("EXPOSURE")
        asset.update!(declared: declared.compact_blank)
        puts "#{asset.name}: #{asset.declared.to_json}"
      end
    end
  end
end

namespace :hob do
  namespace :browse do
    desc "Register (or update) a browser (BROWSE.md): a gofer on somebody's Mac. " \
         "bin/rails \"hob:browse:browser[mini-chrome,gofer,http://mini.tailnet.ts.net:8378,personal]\" KEY_ENV=GOFER_KEY " \
         "(or KEY=<the key itself>) OWNER=jenner ADDR=100.64.0.7 DOMAINS=amazon.com,ynab.com ENABLED=0"
    task :browser, [ :name, :kind, :url, :realm ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:browse:browser[name,kind=gofer,url,realm=personal]\" KEY_ENV= | KEY=" if args[:name].blank?

      Clearance.with("intimate") do
        row = Browser.find_or_initialize_by(name: args[:name])
        row.kind = args[:kind].presence || row.kind || "gofer"
        row.realm = args[:realm].presence || row.realm || "personal"
        row.principal = Principal.find_by!(name: ENV["OWNER"]) if ENV["OWNER"].present?
        row.principal ||= Principal.find_by!(name: "jenner")
        config = row.config.dup
        config["url"] = args[:url] if args[:url].present?
        config = config.except("key", "key_env").merge("key_env" => ENV["KEY_ENV"]) if ENV["KEY_ENV"].present?
        config = config.except("key", "key_env").merge("key" => ENV["KEY"]) if ENV["KEY"].present?
        config["addr"] = ENV["ADDR"].presence if ENV.key?("ADDR")
        config["domains"] = ENV["DOMAINS"].to_s.split(",").map(&:strip).reject(&:blank?).presence if ENV.key?("DOMAINS")
        row.config = config.compact
        row.enabled = ENV["ENABLED"] != "0" if ENV.key?("ENABLED")
        created = row.new_record?
        row.save!
        puts "#{row.name}: #{created ? 'registered' : 'updated'}; #{row.kind} at #{row.url}, realm #{row.realm}, owner #{row.principal.name}" \
             "#{row.domains.any? ? ", domains #{row.domains.join(', ')}" : ''}#{row.enabled? ? '' : ', disabled'}; " \
             "key #{row.config['key_env'].present? ? "from #{row.config['key_env']}#{row.key.blank? ? ' (not set in this environment)' : ''}" : 'stored in the row'}"
        puts "check it: bin/rails \"hob:browse:check[#{row.name}]\""
      end
    end

    desc "List browsers and whether each answers"
    task browsers: :environment do
      Clearance.with("intimate") do
        rows = Browser.includes(:principal).order(:name)
        puts "no browsers; bin/rails \"hob:browse:browser[name,gofer,url,realm]\" KEY_ENV=" if rows.empty?
        rows.each do |row|
          state = "disabled" unless row.enabled?
          state ||= begin
            status = row.adapter.check
            "reachable, #{status['sessions']} session(s) open"
          rescue Browse::Error => e
            "unreachable: #{e.message}"
          end
          puts "#{row.name.ljust(24)} #{row.kind.ljust(8)} #{row.realm.ljust(10)} #{row.principal.name.ljust(10)} #{row.url}  #{state}"
        end
      end
    end

    desc "Check a browser's logins now (or every browser's), and send what BrowseLoginsJob would: " \
         "bin/rails \"hob:browse:logins[mini-chrome]\""
    task :logins, [ :name ] => :environment do |_task, args|
      Clearance.with("intimate") do
        Current.set(surface: Browse::Logins::SURFACE) do
          rows = args[:name].present? ? [ Browser.find_by!(name: args[:name]) ] : Browser.enabled.order(:name).to_a
          rows.each do |row|
            outcome = Browse::Logins.check!(row)
            puts "#{row.name}: #{outcome['error'] || "#{outcome['logins'].size} login(s)"}"
            puts "  none registered: on the mini, bin/gofer login add NAME URL --signed-in WORDS" if outcome["logins"].empty? && !outcome["error"]
            outcome["logins"].each do |login|
              line = "  #{login['name'].to_s.ljust(20)} #{(login['status'] || 'unknown').ljust(11)} since #{login['since'] || '-'}"
              line += "  ← changed" if login["changed"]
              line += "  (check failed: #{login['error']})" if login["error"].present?
              puts line
            end
          end
        end
      end
    end

    desc "Ask one browser how it is: bin/rails \"hob:browse:check[mini-chrome]\""
    task :check, [ :name ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:browse:check[name]\"" if args[:name].blank?

      Clearance.with("intimate") do
        row = Browser.find_by!(name: args[:name])
        begin
          status = row.adapter.check
          puts "#{row.name}: reachable at #{row.url}"
          status.except("reachable").each { |name, value| puts "  #{name}: #{value.is_a?(String) ? value : value.to_json}" }
        rescue Browse::Error => e
          abort "#{row.name}: #{e.class.name.demodulize.downcase}: #{e.message}"
        end
      end
    end

    desc "Open sessions, and who has them"
    task sessions: :environment do
      Clearance.with("intimate") do
        rows = BrowseSession.open.includes(:browser, :principal).order(:created_at)
        puts "no open sessions" if rows.empty?
        rows.each do |row|
          puts "#{row.id}  #{row.browser.name.ljust(16)} #{row.principal.name.ljust(10)} #{row.steps.to_s.rjust(3)} steps  #{row.url}\n    #{row.goal}"
        end
      end
    end
  end
end

# Consoles (KVM.md): KVMs on the household's computers.
namespace :hob do
  namespace :code do
    desc "Register (or update) a GitHub repo an agent may commission work in (CODE.md). " \
         "bin/rails \"hob:code:repo[meluzina-box,jenrzzz/meluzina-box,personal]\" AGENT=meluzina OWNER=jenner " \
         "ABOUT=\"Cloned at ~/workshop on meluzina-box\" ENABLED=0"
    task :repo, [ :name, :repo, :realm ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:code:repo[name,owner/repo,realm=personal]\" AGENT= OWNER= ABOUT=" if args[:name].blank?

      Clearance.with("intimate") do
        row = CodeRepo.find_or_initialize_by(name: args[:name])
        row.repo = args[:repo] if args[:repo].present?
        row.realm = args[:realm].presence || row.realm || "personal"
        row.principal = Principal.find_by!(name: ENV["OWNER"]) if ENV["OWNER"].present?
        row.principal ||= Principal.find_by!(name: "jenner")
        row.agent = Principal.find_by!(name: ENV["AGENT"]) if ENV["AGENT"].present?
        row.about = ENV["ABOUT"].presence if ENV.key?("ABOUT")
        row.enabled = ENV["ENABLED"] != "0" if ENV.key?("ENABLED")
        created = row.new_record?
        row.save!
        puts "#{row.name}: #{created ? 'registered' : 'updated'}; #{row.repo}, realm #{row.realm}, owner #{row.principal.name}, " \
             "#{row.agent.name}'s own#{row.enabled? ? '' : ', disabled'}"
        puts "  there is no forge worker to hand commissions to (hob:forge:setup)" if Commissions.forge.nil?
        puts "grant it: bin/rails \"hob:sentinel:policy[#{row.agent.name},code.*,allow]\" LIMITS='{\"per_day\":6}'"
      end
    end

    desc "List code repos, and the commissions under way"
    task repos: :environment do
      Clearance.with("intimate") do
        rows = CodeRepo.includes(:principal, :agent).order(:name)
        puts "no code repos; bin/rails \"hob:code:repo[name,owner/repo,realm]\" AGENT=" if rows.empty?
        rows.each do |row|
          puts "#{row.name.ljust(20)} #{row.repo.ljust(32)} #{row.realm.ljust(10)} #{row.principal.name.ljust(10)} " \
               "for #{row.agent.name}#{row.enabled? ? '' : '  disabled'}"
        end
        Mission.where("payload->>'kind' = ?", Commissions::KIND).order(created_at: :desc).limit(10).each do |mission|
          puts "  #{mission.id}  #{mission.status.ljust(9)} #{mission.created_at.utc.iso8601}  #{mission.title}" \
               "#{mission.error.present? ? "  (#{mission.error.truncate(80)})" : ''}"
        end
      end
    end
  end

  namespace :shell do
    desc "Register (or update) a machine an agent may run commands on (SHELL.md), over ssh. " \
         "bin/rails \"hob:shell:host[meluzina-box,meluzina@100.64.0.9,household]\" KEY_ENV=MELUZINA_BOX_KEY " \
         "(or KEY=<the private key>) OWNER=jenner AGENT=meluzina ABOUT=\"Her own server; serves meluzina.example\" PORT=22 ENABLED=0. " \
         "AGENT= (empty) gives a host back to every agent."
    task :host, [ :name, :login, :realm ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:shell:host[name,user@host,realm=household]\" KEY_ENV= | KEY= OWNER= AGENT= ABOUT= PORT=" if args[:name].blank?

      Clearance.with("intimate") do
        row = ShellHost.find_or_initialize_by(name: args[:name])
        row.kind ||= "ssh"
        row.realm = args[:realm].presence || row.realm || "household"
        row.principal = Principal.find_by!(name: ENV["OWNER"]) if ENV["OWNER"].present?
        row.principal ||= Principal.find_by!(name: "jenner")
        row.agent = ENV["AGENT"].present? ? Principal.find_by!(name: ENV["AGENT"]) : nil if ENV.key?("AGENT")
        row.about = ENV["ABOUT"].presence if ENV.key?("ABOUT")
        config = row.config.dup
        if args[:login].present?
          user, _, address = args[:login].rpartition("@")
          abort "login is user@host" if user.blank? || address.blank?
          moved = config["host"].present? && (config["host"] != address || config["user"] != user)
          config = config.except("host_key") if moved
          config.merge!("user" => user, "host" => address)
        end
        config["port"] = ENV["PORT"].presence&.to_i if ENV.key?("PORT")
        config = config.except("key", "key_env").merge("key_env" => ENV["KEY_ENV"]) if ENV["KEY_ENV"].present?
        config = config.except("key", "key_env").merge("key" => ENV["KEY"]) if ENV["KEY"].present?
        row.config = config.compact
        row.enabled = ENV["ENABLED"] != "0" if ENV.key?("ENABLED")
        created = row.new_record?
        row.save!
        puts "#{row.name}: #{created ? 'registered' : 'updated'}; #{row.login}, realm #{row.realm}, owner #{row.principal.name}" \
             "#{row.agent ? ", #{row.agent.name}'s own" : ''}#{row.enabled? ? '' : ', disabled'}; " \
             "key #{row.config['key_env'].present? ? "from #{row.config['key_env']}#{row.key.blank? ? ' (not set in this environment)' : ''}" : 'stored in the row'}"
        if row.host_key.blank?
          puts "not trusted yet: bin/rails \"hob:shell:trust[#{row.name}]\""
        else
          puts "check it: bin/rails \"hob:shell:check[#{row.name}]\""
        end
      end
    end

    desc "Trust a machine: log in with hob's key, show the machine's own key, and pin it, so hob connects only to " \
         "that machine from then on. Compare what it prints with `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` " \
         "on the machine. Run it again after the machine is rebuilt. bin/rails \"hob:shell:trust[meluzina-box]\""
    task :trust, [ :name ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:shell:trust[name]\"" if args[:name].blank?

      Clearance.with("intimate") do
        row = ShellHost.find_by!(name: args[:name])
        abort "#{row.name} is a #{row.kind} host; only ssh hosts have a key to trust" unless row.adapter.respond_to?(:scan)
        begin
          seen = row.adapter.scan
        rescue Shells::Error => e
          abort "#{row.name}: #{e.class.name.demodulize.downcase}: #{e.message}"
        end
        was = row.host_key
        row.update!(config: row.config.merge("host_key" => seen))
        puts "#{row.name}: #{row.login} shows #{seen}"
        puts(was.present? && was != seen ? "  replaced #{was}" : "  pinned")
        puts "check it: bin/rails \"hob:shell:check[#{row.name}]\""
      end
    end

    desc "List shell hosts and whether each answers"
    task hosts: :environment do
      Clearance.with("intimate") do
        rows = ShellHost.includes(:principal, :agent).order(:name)
        puts "no shell hosts; bin/rails \"hob:shell:host[name,user@host,realm]\" KEY_ENV=" if rows.empty?
        rows.each do |row|
          state = "disabled" unless row.enabled?
          state ||= begin
            row.adapter.check && "reachable"
          rescue Shells::Error => e
            "unreachable: #{e.message}"
          end
          puts "#{row.name.ljust(20)} #{row.login.ljust(32)} #{row.realm.ljust(10)} #{row.principal.name.ljust(10)} " \
               "#{(row.agent ? "for #{row.agent.name}" : '').ljust(14)} #{state}"
        end
      end
    end

    desc "Ask one shell host how it is: hob's key is taken, the machine is the one trusted, a command runs. " \
         "bin/rails \"hob:shell:check[meluzina-box]\""
    task :check, [ :name ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:shell:check[name]\"" if args[:name].blank?

      Clearance.with("intimate") do
        row = ShellHost.find_by!(name: args[:name])
        begin
          status = row.adapter.check
          puts "#{row.name}: reachable"
          status.except("reachable").each { |name, value| puts "  #{name}: #{value.is_a?(String) ? value : value.to_json}" }
        rescue Shells::Error => e
          abort "#{row.name}: #{e.class.name.demodulize.downcase}: #{e.message}"
        end
      end
    end
  end

  namespace :console do
    desc "Register (or update) a console (KVM.md): a JetKVM, through its bridge. " \
         "bin/rails \"hob:console:console[jenner-mac,jetkvm,http://bridgehost.tailnet.ts.net:8379,personal]\" KEY_ENV=KVM_BRIDGE_KEY " \
         "(or KEY=<the key itself>) OWNER=jenner MACHINE=\"Jenner's MacBook\" ADDR=100.64.0.7 ENABLED=0"
    task :console, [ :name, :kind, :url, :realm ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:console:console[name,kind=jetkvm,url,realm=personal]\" KEY_ENV= | KEY= OWNER= MACHINE=" if args[:name].blank?

      Clearance.with("intimate") do
        row = Console.find_or_initialize_by(name: args[:name])
        row.kind = args[:kind].presence || row.kind || "jetkvm"
        row.realm = args[:realm].presence || row.realm || "personal"
        row.principal = Principal.find_by!(name: ENV["OWNER"]) if ENV["OWNER"].present?
        row.principal ||= Principal.find_by!(name: "jenner")
        row.machine = ENV["MACHINE"].presence if ENV.key?("MACHINE")
        config = row.config.dup
        config["url"] = args[:url] if args[:url].present?
        config = config.except("key", "key_env").merge("key_env" => ENV["KEY_ENV"]) if ENV["KEY_ENV"].present?
        config = config.except("key", "key_env").merge("key" => ENV["KEY"]) if ENV["KEY"].present?
        config["addr"] = ENV["ADDR"].presence if ENV.key?("ADDR")
        row.config = config.compact
        row.enabled = ENV["ENABLED"] != "0" if ENV.key?("ENABLED")
        created = row.new_record?
        row.save!
        puts "#{row.name}: #{created ? 'registered' : 'updated'}; #{row.kind} at #{row.url}, realm #{row.realm}, owner #{row.principal.name}" \
             "#{row.machine ? ", machine #{row.machine}" : ''}#{row.enabled? ? '' : ', disabled'}; " \
             "key #{row.config['key_env'].present? ? "from #{row.config['key_env']}#{row.key.blank? ? ' (not set in this environment)' : ''}" : 'stored in the row'}"
        puts "check it: bin/rails \"hob:console:check[#{row.name}]\""
      end
    end

    desc "List consoles and whether each answers"
    task consoles: :environment do
      Clearance.with("intimate") do
        rows = Console.includes(:principal).order(:name)
        puts "no consoles; bin/rails \"hob:console:console[name,jetkvm,url,realm]\" KEY_ENV=" if rows.empty?
        rows.each do |row|
          state = "disabled" unless row.enabled?
          state ||= begin
            status = row.adapter.check
            video = status.dig("device", "video")
            video_note = video.is_a?(Hash) ? ", video #{video['ready'] ? 'ready' : (video['error'] || 'not ready')}" : ""
            "reachable#{video_note}#{status['session'] ? ', in use' : ''}"
          rescue Consoles::Error => e
            "unreachable: #{e.message}"
          end
          puts "#{row.name.ljust(20)} #{row.kind.ljust(7)} #{row.realm.ljust(10)} #{row.principal.name.ljust(10)} #{row.machine.to_s.ljust(20)} #{row.url}  #{state}"
        end
      end
    end

    desc "Ask one console how it is: the bridge answers, the device answers, video ready. Connects to the " \
         "KVM for a moment, which cuts off anyone using it in a browser. bin/rails \"hob:console:check[jenner-mac]\""
    task :check, [ :name ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:console:check[name]\"" if args[:name].blank?

      Clearance.with("intimate") do
        row = Console.find_by!(name: args[:name])
        begin
          status = row.adapter.check(probe: true)
          puts "#{row.name}: the bridge answers at #{row.url}"
          status.except("reachable").each { |name, value| puts "  #{name}: #{value.is_a?(String) ? value : value.to_json}" }
          video = status.dig("device", "video")
          abort "#{row.name}: the bridge did not say how the device is" unless video.is_a?(Hash)
          abort "#{row.name}: video is not ready: #{video['error'] || 'no reason given'}" unless video["ready"]

          puts "#{row.name}: video ready, #{video['width']}x#{video['height']}"
        rescue Consoles::Error => e
          abort "#{row.name}: #{e.class.name.demodulize.downcase}: #{e.message}"
        end
      end
    end

    desc "Open sessions, and who has them"
    task sessions: :environment do
      Clearance.with("intimate") do
        rows = ConsoleSession.open.includes(:console, :principal).order(:created_at)
        puts "no open sessions" if rows.empty?
        rows.each do |row|
          puts "#{row.id}  #{row.console.name.ljust(16)} #{row.principal.name.ljust(10)} #{row.steps.to_s.rjust(3)} steps  until #{row.expires_at.iso8601}\n    #{row.goal}"
        end
      end
    end

    desc "End a session now, as a person: bin/rails \"hob:console:close[01J...]\""
    task :close, [ :id ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:console:close[session id]\"" if args[:id].blank?

      Clearance.with("intimate") do
        person = Principal.find_by!(name: ENV.fetch("AS", "jenner"))
        Current.set(principal: person, clearance: "intimate", surface: "rake") do
          session = Consoles.close(args[:id])
          puts "#{session['id']}: #{session['status']}#{session['close_reason'] && " (#{session['close_reason']})"}"
        end
      end
    end
  end
end

# Records (RECORDS.md): what the household's agents keep.
namespace :hob do
  namespace :records do
    desc "Make (or change) a record collection as a person. bin/rails \"hob:records:collection[amazon-orders,household,order_id]\" " \
         "OWNER=jenner SCHEMA=path/to/schema.json (SCHEMA=none drops it) DESCRIPTION='...' EMBED=text (a field to search by meaning; none drops it)"
    task :collection, [ :name, :realm, :key ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:records:collection[name,realm,key]\" DESCRIPTION= SCHEMA= OWNER=" if args[:name].blank?

      Clearance.with("intimate") do
        Current.set(clearance: "intimate") do
          schema = case ENV["SCHEMA"]
          when nil then :unset
          when "none", "" then nil
          else JSON.parse(File.read(ENV["SCHEMA"]))
          end
          existing = RecordCollection.find_by(name: args[:name])
          begin
            if existing
              abort "#{existing.name} is retracted; restore it in /admin/records first" if existing.retracted?
              attrs = { "collection" => existing.name, "reason" => "changed from a terminal" }
              attrs["description"] = ENV["DESCRIPTION"] if ENV["DESCRIPTION"].present?
              attrs["schema"] = schema unless schema == :unset
              attrs["embed"] = ENV["EMBED"] == "none" ? nil : ENV["EMBED"] if ENV.key?("EMBED")
              result = Records.update_collection(attrs)
              row = result["collection"]
              puts "#{row['name']}: #{result['changed'] ? 'updated' : 'unchanged'}; schema version #{row['schema_version']}" \
                   "#{result['refused'].positive? ? ", #{result['refused']} current records the schema would refuse (hob:records:check)" : ''}"
            else
              owner = Principal.find_by!(name: ENV["OWNER"].presence || "jenner")
              abort "usage: DESCRIPTION='what it holds and why' is required for a new collection" if ENV["DESCRIPTION"].blank?
              row = Records.create_collection(
                { "name" => args[:name], "realm" => args[:realm].presence || "household", "key" => args[:key],
                  "description" => ENV["DESCRIPTION"], "schema" => schema == :unset ? nil : schema,
                  "embed" => ENV["EMBED"].presence }, owner: owner
              )
              puts "#{row.name}: made; realm #{row.realm}, key #{row.key_path}, owner #{row.principal.name}, " \
                   "#{row.schema ? 'with a schema' : 'no schema'}"
            end
          rescue Records::Error => e
            abort "#{e.class.name.demodulize.downcase}: #{e.message}"
          end
        end
      end
    end

    desc "Embed what a searchable collection has no vector for yet: bin/rails \"hob:records:embed[meluzina-archive]\" (needs an `embedding` role)"
    task :embed, [ :name ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:records:embed[name]\"" if args[:name].blank?

      Clearance.with("intimate") do
        collection = RecordCollection.live.find_by!(name: args[:name])
        abort "#{collection.name} does not embed; set EMBED= with hob:records:collection" unless collection.embed_path
        abort "no `embedding` model role" unless Memory::Embedder.available?

        puts "#{collection.name}: embedded #{Records::Search.backfill!(collection)}, " \
             "#{collection.records.live.where(embedding: nil).count} still without a vector"
      end
    end

    desc "Import records from NDJSON ({ data, observed_at?, source?, links? } per line) as a person: " \
         "bin/rails \"hob:records:import[meluzina-archive,path/to/archive.ndjson]\" OWNER=jenner"
    task :import, [ :name, :path ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:records:import[name,path]\" OWNER=" if args[:name].blank? || args[:path].blank?

      owner = Principal.find_by!(name: ENV["OWNER"].presence || "jenner")
      collection = Clearance.with("intimate") { RecordCollection.live.find_by!(name: args[:name]) }
      writer = Records::Writer.new(principal: owner, surface: "import")
      changed = unchanged = 0
      # At the collection's own realm: nothing here can write above it.
      Clearance.with(collection.realm) do
        Current.set(principal: owner, clearance: collection.realm) do
          File.foreach(args[:path]).map { |line| line.strip.presence && JSON.parse(line) }.compact
              .each_slice(Records::BATCH_LIMIT).with_index do |slice, index|
            result = Records.put_many({ "collection" => collection.name, "records" => slice }, by: writer)
            changed += result["changed"]
            unchanged += result["unchanged"]
            print "\r#{collection.name}: #{changed} written, #{unchanged} unchanged (batch #{index + 1})"
          rescue Records::Error => e
            abort "\nbatch #{index + 1}: #{e.class.name.demodulize.downcase}: #{e.message}"
          end
        end
      end
      waiting = Clearance.with(collection.realm) { collection.records.live.where(embedding: nil).count }
      puts "\n#{collection.name}: done; #{waiting} without a vector#{waiting.positive? && collection.embed_path ? ' (hob:records:embed)' : ''}"
    end

    desc "List record collections: realm, owner, key, schema version, how many records, last write"
    task collections: :environment do
      Clearance.with("intimate") do
        rows = RecordCollection.includes(:principal, :proposed_by).order(:name)
        puts "no record collections; bin/rails \"hob:records:collection[name,realm,key]\" DESCRIPTION=" if rows.empty?
        rows.each do |row|
          live = row.records.live
          puts "#{row.name.ljust(24)} #{row.realm.ljust(10)} #{row.principal.name.ljust(10)} key #{row.key_path.ljust(14)} " \
               "schema v#{row.schema_version}#{row.schema ? '' : ' (none)'}  #{live.count} records, last #{live.maximum(:updated_at)&.utc&.iso8601 || 'never'}" \
               "#{row.proposed_by ? "  (asked for by #{row.proposed_by.name})" : ''}#{row.retracted? ? '  RETRACTED' : ''}"
        end
      end
    end

    desc "List the current records a collection's schema would now refuse: bin/rails \"hob:records:check[amazon-orders]\""
    task :check, [ :name ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:records:check[name]\"" if args[:name].blank?

      Clearance.with("intimate") do
        collection = RecordCollection.find_by!(name: args[:name])
        refused = Records.refusals(collection)
        puts "#{collection.name}: every current record meets schema version #{collection.schema_version}" if refused.empty?
        refused.each { |record, problems| puts "#{record.ref} (v#{record.version}, schema v#{record.schema_version}): #{problems.join('; ')}" }
      end
    end
  end
end

namespace :hob do
  namespace :schedules do
    desc "Create or retime a schedule hob owns (SCHEDULES.md). bin/rails \"hob:schedules:set[name,0 7 * * *,assignee]\" " \
         "TITLE= BRIEF= PAYLOAD='{\"kind\":...}' REALM=household TZ_NAME=America/Los_Angeles PRIORITY=0 DESCRIPTION= ENABLED=0|1"
    task :set, [ :name, :cron, :assignee ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:schedules:set[name,cron,assignee]\" TITLE=..." if args[:name].blank?

      Clearance.with("intimate") do
        schedule = Schedule.find_or_initialize_by(created_by: nil, name: args[:name])
        schedule.cron = args[:cron] if args[:cron].present?
        schedule.assignee = Principal.find_by!(name: args[:assignee]) if args[:assignee].present?
        schedule.title = ENV["TITLE"] if ENV.key?("TITLE")
        schedule.title ||= schedule.name
        schedule.brief = ENV["BRIEF"].presence if ENV.key?("BRIEF")
        schedule.payload = JSON.parse(ENV["PAYLOAD"]) if ENV.key?("PAYLOAD")
        schedule.realm = ENV["REALM"] if ENV.key?("REALM")
        schedule.realm ||= "household"
        schedule.time_zone = ENV["TZ_NAME"] if ENV.key?("TZ_NAME")
        schedule.time_zone = ENV.fetch("HOB_TIME_ZONE", "Etc/UTC") if schedule.new_record? && !ENV.key?("TZ_NAME")
        schedule.priority = ENV["PRIORITY"].to_i if ENV.key?("PRIORITY")
        schedule.description = ENV["DESCRIPTION"] if ENV.key?("DESCRIPTION")
        schedule.enabled = ENV["ENABLED"] != "0" if ENV.key?("ENABLED")
        abort schedule.errors.full_messages.to_sentence unless schedule.save

        puts "#{schedule.name}: #{schedule.cron} (#{schedule.time_zone}) → #{schedule.assignee.name}, " \
             "next #{schedule.next_fire_at&.utc&.iso8601 || 'never (disabled)'}"
      end
    end

    desc "Every schedule: who made it, what it queues, when it fires next"
    task list: :environment do
      Clearance.with("intimate") do
        rows = Schedule.includes(:assignee, :created_by).order(:next_fire_at, :name)
        puts "no schedules" if rows.empty?
        rows.each do |s|
          state = s.enabled? ? "next #{s.next_fire_at&.utc&.iso8601}" : "disabled"
          skips = ", #{s.skipped_count} skipped" if s.skipped_count.positive?
          puts "#{s.name.ljust(28)} #{(s.created_by&.name || 'hob').ljust(10)} → #{s.assignee.name.ljust(10)} " \
               "#{s.cron} (#{s.time_zone})  #{state}  fired #{s.fired_count}#{skips}\n    #{s.title}"
        end
      end
    end

    desc "Delete a schedule: bin/rails \"hob:schedules:drop[name]\" (BY=<principal> for one an agent made)"
    task :drop, [ :name ] => :environment do |_task, args|
      Clearance.with("intimate") do
        by = ENV["BY"].presence && Principal.find_by!(name: ENV["BY"])
        Schedule.find_by!(created_by: by, name: args[:name]).destroy!
        puts "dropped #{args[:name]}"
      end
    end

    desc "Fire one schedule now, as if it were due: bin/rails \"hob:schedules:fire[name]\" (BY=<principal> for one an agent made). " \
         "Skipped, as always, while its last mission is open."
    task :fire, [ :name ] => :environment do |_task, args|
      Clearance.with("intimate") do
        by = ENV["BY"].presence && Principal.find_by!(name: ENV["BY"])
        schedule = Schedule.find_by!(created_by: by, name: args[:name])
        mission = schedule.fire!
        puts mission ? "#{schedule.name}: queued #{mission.id}" : "#{schedule.name}: skipped; #{schedule.last_mission_id} is still open"
      end
    end

    desc "Fire whatever is due now, as ScheduleTickJob does every minute (for when bin/jobs is not running)"
    task tick: :environment do
      fired = ScheduleTickJob.new.perform
      puts "nothing due" if fired.empty?
      fired.each { |schedule, mission| puts "#{schedule.name}: #{mission ? "queued #{mission.id}" : 'skipped, last mission still open'}" }
    end
  end
end

namespace :hob do
  namespace :upkeep do
    desc "Give every household repo on Coolify its upkeep schedules (SCHEDULES.md); UpkeepDiscoverJob does this weekly. DRY=1 to only show"
    task discover: :environment do
      Clearance.with("intimate") do
        report = Upkeep.discover!(dry_run: ENV["DRY"] == "1")
        puts "#{ENV['DRY'] == '1' ? '(dry run) ' : ''}repos: #{report.repos.join(', ').presence || 'none'} (owners #{Upkeep.owners.join(', ')})"
        %i[created updated disabled].each { |k| puts "#{k}: #{report[k].join(', ')}" if report[k].any? }
      end
    end

    desc "Read the kept repos' checks and queue a forge fix for each red branch (SCHEDULES.md); UpkeepChecksJob does this every 15 minutes. DRY=1 to only show"
    task checks: :environment do
      Clearance.with("intimate") do
        report = Upkeep::Checks.watch!(dry_run: ENV["DRY"] == "1")
        report.checked.sort.each { |repo, state| puts "#{repo}: #{state}" }
        report.errors.each { |repo, error| puts "#{repo}: could not read: #{error}" }
        puts "#{ENV['DRY'] == '1' ? '(dry run) would queue' : 'queued'} fixes: #{report.queued.join(', ')}" if report.queued.any?
      end
    end

    desc "Run a repo's upkeep now: bin/rails \"hob:upkeep:run[hob]\" or \"hob:upkeep:run[jenrzzz/hob,major]\""
    task :run, [ :repo, :scope ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:upkeep:run[repo,minor|major]\"" if args[:repo].blank?

      scope = args[:scope].presence || "minor"
      name = Clearance.with("intimate") { Upkeep.schedule_for(args[:repo], scope)&.name }
      abort "no #{scope} upkeep schedule for #{args[:repo]}; bin/rails hob:upkeep:discover" if name.nil?

      Rake::Task["hob:schedules:fire"].invoke(name)
    end
  end
end

# Code TODOs (CODE_TODOS.md): the repos' TODOs, kept as todos.
namespace :hob do
  namespace :code_todos do
    desc "Sync the repos' TODOs into HOB_CODE_TODOS_LIST (what CodeTodosSyncJob does every six hours). DRY=1 to only show; REPOS=owner/a,owner/b for some"
    task sync: :environment do
      abort "set HOB_CODE_TODOS_LIST and HOB_CODE_TODOS_GITHUB_TOKEN (or HOB_GITHUB_TOKEN)" unless CodeTodos.configured?

      dry = ENV["DRY"] == "1"
      only = ENV["REPOS"].to_s.split(",").map(&:strip).reject(&:empty?)
      Clearance.with("intimate") do
        report = CodeTodos.sync!(dry_run: dry, only: only)
        puts "#{'(dry run) ' if dry}#{report}"
        report.created.each { |line| puts "  + #{line}" }
        report.completed.each { |line| puts "  - #{line}" }
      end
    end
  end
end

# People (PEOPLE.md): who the household knows, and what is still open.
namespace :hob do
  namespace :people do
    desc "Read every text backend's stream since the last run into events and loops (what PeopleSyncJob does)"
    task sync: :environment do
      Clearance.with("intimate") do
        Current.set(surface: People::Sync::SURFACE) { People::Sync.run!.each { |report| puts report } }
      end
    end

    desc "Read back over a text backend's messages from a date into events and loops: " \
         "bin/rails \"hob:people:backfill[jenner-messages,2026-09-01]\". Safe to repeat; run hob:people:sync first"
    task :backfill, [ :backend, :since ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:people:backfill[backend,YYYY-MM-DD]\"" if args[:backend].blank?

      Clearance.with("intimate") do
        Current.set(surface: People::Sync::SURFACE) do
          backend = TextBackend.find_by!(name: args[:backend])
          since = args[:since].present? ? Date.iso8601(args[:since]).in_time_zone(Texts.zone) : 30.days.ago
          puts People::Sync.backfill!(backend, since: since)
        end
      end
    end

    desc "Start the Rolodex from a text backend's chats: a person per participant, a group per group chat. " \
         "bin/rails \"hob:people:seed[jenner-messages]\""
    task :seed, [ :backend ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:people:seed[backend]\"" if args[:backend].blank?

      Clearance.with("intimate") do
        result = People::Sync.seed!(TextBackend.find_by!(name: args[:backend]))
        puts "#{result[:chats]} chats read; #{result[:groups]} group chats; #{result[:people]} people known"
      end
    end

    desc "List open loops, the longest-waiting first: bin/rails hob:people:loops [OLDER_THAN=7]"
    task loops: :environment do
      Clearance.with("intimate") do
        filters = { "limit" => 200 }
        filters["older_than"] = ENV["OLDER_THAN"] if ENV["OLDER_THAN"].present?
        rows = People.loops(filters)["loops"]
        puts "no open loops" if rows.empty?
        rows.each do |row|
          puts "#{row['id']}  #{row['age_days'].to_s.rjust(4)}d  #{row['kind'].ljust(18)} #{(row.dig('person', 'display_name') || row.dig('group', 'name')).to_s.ljust(24)} " \
               "#{row['realm'].ljust(9)} #{row['summary']}"
        end
      end
    end

    desc "Mark services as automated and dismiss their open loops: everyone whose handles say so (a short code, a toll-free " \
         "number, a no-reply or RCS-agent address), and anyone named: bin/rails \"hob:people:automated[<id or handle> ...]\" OWNER=jenner"
    task automated: :environment do |_task, args|
      owner = Principal.find_by!(name: ENV["OWNER"].presence || "jenner")
      by = People::Writer.new(principal: owner, surface: "terminal")
      Clearance.with("intimate") do
        found = People.automate_by_handle!(by: by)
        args.extras.each do |ref|
          person = People.person!(ref)
          found[person] = People.automate!(person, by: by)
        rescue People::Error => e
          abort e.message
        end
        puts "no one to mark" if found.empty?
        found.each { |person, loops| puts "#{person.id}  #{person.display_name.ljust(40)} automated; #{loops.size} open loops dismissed" }
      end
    end

    desc "Move a person to another realm, with their handles: bin/rails \"hob:people:realm[<person id or handle>,household]\". " \
         "Lowering it lets that realm see they exist; their events, loops, and notes keep their own realms"
    task :realm, [ :person, :realm ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:people:realm[person,realm]\"" if args[:person].blank? || args[:realm].blank?

      Clearance.with("intimate") do
        person = People.person!(args[:person])
        Realm.rank_of(args[:realm])
        Person.transaction do
          person.update!(realm: args[:realm])
          person.handles.update_all(realm: args[:realm])
          person.memberships.includes(:group).each { |m| m.update!(realm: People.higher(args[:realm], m.group.realm)) }
        end
        puts "#{person.display_name} (#{person.id}) is #{person.realm}"
      rescue People::Error, ArgumentError => e
        abort e.message
      end
    end
  end
end

# Situation (SITUATION.md): a household person's expiring present moment.
namespace :hob do
  desc "Show a person's current facets and topics: bin/rails \"hob:situation[jenner]\""
  task :situation, [ :person ] => :environment do |_task, args|
    abort "usage: bin/rails \"hob:situation[person]\"" if args[:person].blank?

    Clearance.with("intimate") do
      person = Principal.find_by!(name: args[:person], kind: "human")
      Current.set(principal: person, clearance: "intimate", surface: "terminal") do
        puts JSON.pretty_generate(Situation.get({ "person" => person.name }))
      end
    end
  end

  namespace :situation do
    desc "Set a facet: bin/rails \"hob:situation:set[jenner,availability]\" VALUE='{" \
         "\"state\":\"do_not_disturb\"}' REALM=personal BASIS=stated TTL=7200 OBSERVED_AT=..."
    task :set, [ :person, :kind ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:situation:set[person,kind]\" VALUE='{" \
            "\"state\":\"busy\"}' [REALM=] [BASIS=] [TTL=]" if args[:person].blank? || args[:kind].blank? || ENV["VALUE"].blank?

      Clearance.with("intimate") do
        person = Principal.find_by!(name: args[:person], kind: "human")
        writer = Principal.find_by!(name: ENV["BY"].presence || person.name, kind: "human")
        Current.set(principal: writer, clearance: "intimate", surface: "terminal") do
          observation = { "kind" => args[:kind], "value" => JSON.parse(ENV.fetch("VALUE")) }
          observation["realm"] = ENV["REALM"] if ENV["REALM"].present?
          observation["basis"] = ENV["BASIS"] if ENV["BASIS"].present?
          observation["ttl"] = ENV["TTL"] if ENV["TTL"].present?
          observation["observed_at"] = ENV["OBSERVED_AT"] if ENV["OBSERVED_AT"].present?
          row = Situation.observe(person: person, observations: [ observation ],
                                  by: Situation::Writer.new(principal: writer, surface: "terminal", clearance: "intimate")).sole
          puts "#{person.name}: #{row.kind} at #{row.realm} until #{row.expires_at.utc.iso8601} (#{row.id})"
        end
      end
    rescue JSON::ParserError => e
      abort "VALUE is not JSON: #{e.message}"
    rescue Situation::Error => e
      abort e.message
    end

    desc "Set or refresh a topic: bin/rails \"hob:situation:topic[jenner,adu-permit]\" TEXT='county says two more weeks'"
    task :topic, [ :person, :slot ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:situation:topic[person,slot]\" TEXT=... [DETAIL=] [REALM=] [TTL=]" \
        if args[:person].blank? || args[:slot].blank? || ENV["TEXT"].blank?

      Clearance.with("intimate") do
        person = Principal.find_by!(name: args[:person], kind: "human")
        writer = Principal.find_by!(name: ENV["BY"].presence || person.name, kind: "human")
        Current.set(principal: writer, clearance: "intimate", surface: "terminal") do
          observation = { "kind" => "topic", "slot" => args[:slot],
                          "value" => { "text" => ENV["TEXT"], "detail" => ENV["DETAIL"].presence }.compact }
          observation["realm"] = ENV["REALM"] if ENV["REALM"].present?
          observation["ttl"] = ENV["TTL"] if ENV["TTL"].present?
          row = Situation.observe(person: person, observations: [ observation ],
                                  by: Situation::Writer.new(principal: writer, surface: "terminal", clearance: "intimate")).sole
          puts "#{person.name}: topic #{row.slot} at #{row.realm} until #{row.expires_at.utc.iso8601} (#{row.id})"
        end
      end
    rescue Situation::Error => e
      abort e.message
    end

    desc "End a facet or topic: bin/rails \"hob:situation:end[jenner,topic,adu-permit]\""
    task :end, [ :person, :kind, :slot ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:situation:end[person,kind,slot?]\"" if args[:person].blank? || args[:kind].blank?

      Clearance.with("intimate") do
        person = Principal.find_by!(name: args[:person], kind: "human")
        writer = Principal.find_by!(name: ENV["BY"].presence || person.name, kind: "human")
        Current.set(principal: writer, clearance: "intimate", surface: "terminal") do
          rows = Situation.end_observation(
            person: person, kind: args[:kind], slot: args[:slot],
            by: Situation::Writer.new(principal: writer, surface: "terminal", clearance: "intimate")
          )
          puts rows.any? ? "#{person.name}: ended #{rows.size} #{args[:kind]} observation(s)" : "#{person.name}: nothing current to end"
        end
      end
    rescue Situation::Error => e
      abort e.message
    end
  end

  # The memory plane (MEMORY.md).
  namespace :memory do
    desc "Embed observations that have no vector yet, through the `embedding` role (MEMORY.md). LIMIT=1000"
    task embed: :environment do
      abort "no `embedding` model role; observations recall by entity, words, and recency until there is one" unless Memory::Embedder.available?

      Clearance.with("intimate") do
        todo = Observation.where(embedding: nil).order(:created_at).limit(ENV.fetch("LIMIT", 1000).to_i).to_a
        done = Memory::Embedder.embed!(todo)
        puts "embedded #{done.size} of #{todo.size}"
      end
    end

    desc "What a persona has noted about someone: bin/rails \"hob:memory:file[velvet,principal:jenner]\" REALM=intimate"
    task :file, [ :persona, :about ] => :environment do |_task, args|
      Clearance.with(ENV.fetch("REALM", "intimate")) do
        persona = Persona.find_by!(key: args[:persona])
        Memory.file(persona: persona, about: args[:about]).each { |o| puts Memory.line(o) + " [#{o.realm}]" }
      end
    end

    desc "The long look: a review of a persona's file by the `review` role: bin/rails \"hob:memory:review[presence]\" REALM=intimate"
    task :review, [ :persona ] => :environment do |_task, args|
      Clearance.with(ENV.fetch("REALM", "intimate")) do
        Current.set(surface: "review") do
          outcome = PersonaSheet::Review.new(Persona.find_by!(key: args[:persona])).call
          puts "window #{outcome.window.to_json}"
          outcome.proposed.each { |rev| puts "proposed v#{rev.version}: #{rev.rationale}\n   #{rev.ops.to_json}" }
          (outcome.insights + outcome.ruts).each { |o| puts "#{o.kind}: #{o.body}" }
          outcome.dropped.each { |d| puts "dropped: #{d[:reason]}" }
        end
      end
    end

    desc "A persona's sheet as a clearance sees it, and its pending revisions: bin/rails \"hob:memory:sheet[velvet]\" REALM=intimate"
    task :sheet, [ :persona ] => :environment do |_task, args|
      Clearance.with(ENV.fetch("REALM", "intimate")) do
        persona = Persona.find_by!(key: args[:persona])
        puts PersonaSheet.new(persona).render || "(an empty sheet)"
        persona.sheet_revisions.where(status: "proposed").order(:version).each do |rev|
          puts "proposed v#{rev.version} (#{rev.realm}, via #{rev.proposed_via}): #{rev.rationale} — cites #{rev.citations.join(', ')}"
        end
      end
    end
  end
end

namespace :hob do
  namespace :irc do
    desc "Make (or retune) a channel on hob's IRC as a person (IRC.md), at any realm: " \
         "bin/rails \"hob:irc:channel[#upstairs,personal]\" TOPIC=\"not for the kitchen\" BY=jenner. Agents open household ones by joining"
    task :channel, [ :name, :realm ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:irc:channel[#name,realm]\" TOPIC=" if args[:name].blank?

      Clearance.with("intimate") do
        channel = Irc.channel_by_person!(args[:name], realm: args[:realm].presence || Irc::COMMONS, topic: ENV["TOPIC"],
                                         by: ENV["BY"].presence && Principal.find_by!(name: ENV["BY"]))
        puts "#{channel.name} (#{channel.realm})#{channel.topic.present? ? ": #{channel.topic}" : ''}"
      rescue Irc::Error, ArgumentError => e
        abort e.message
      end
    end

    desc "Put an agent in a channel as a person (IRC.md, \"Invited\"): the way in for one whose floor is above what " \
         "it may open. bin/rails \"hob:irc:invite[#upstairs,celestia]\" BY=jenner"
    task :invite, [ :name, :nick ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:irc:invite[#channel,nick]\" BY=person" if args[:nick].blank? || ENV["BY"].blank?

      Clearance.with("intimate") do
        result = Irc.invite(Principal.find_by!(name: ENV["BY"]), args[:nick], args[:name])
        puts result["already"] ? "#{result['nick']} is already in #{result['channel']}" :
                                 "#{result['nick']} is in #{result['channel']}, with #{(result['members'] - [ result['nick'] ]).join(', ').presence || 'nobody else'}"
      rescue Irc::Error => e
        abort e.message
      end
    end

    desc "Give a channel a pulse (IRC.md, \"The pulse\"): when it goes quiet or loops, its host persona is woken to " \
         "bring it something. bin/rails \"hob:irc:pulse[#upstairs,meluzina]\" QUIET=180 LOOP_LINES=24 LOOP_NICKS=2 " \
         "STALE=40 GAP=240 PER_DAY=3 ROTATE=1 (each persona there in turn; 0 for the one host); OFF=1 stops it; with no host, shows it"
    task :pulse, [ :name, :host ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:irc:pulse[#channel,persona]\"" if args[:name].blank?

      Clearance.with("intimate") do
        channel = IrcChannel.channels.find_by(name: args[:name].to_s.strip.downcase) or abort "there is no #{args[:name]}"
        if ENV["OFF"].present?
          channel.update!(pulse: nil)
          next puts("#{channel.name} has no pulse now")
        end
        if args[:host].present?
          persona = Persona.find_by(key: args[:host]) or abort "no persona #{args[:host]}"
          config = channel.pulse.to_h.merge("host" => persona.key)
          { "QUIET" => "quiet_minutes", "LOOP_LINES" => "loop_lines", "LOOP_NICKS" => "loop_nicks",
            "STALE" => "stale_lines", "GAP" => "gap_minutes", "PER_DAY" => "per_day", "OVERHEAR" => "overhear" }.each do |env, key|
            config[key] = Integer(ENV[env]) if ENV[env].present?
          end
          config["rotate"] = ENV["ROTATE"] == "1" if ENV["ROTATE"].present?
          problems = Irc::Pulse.problems(config)
          abort problems.join("; ") if problems.any?

          agent = PersonaLife.new(persona).agent
          warn "#{persona.key} has no agent: the pulse cannot wake her until she does" if agent.nil?
          warn "#{agent.name} is not in #{channel.name}: invite her (hob:irc:invite)" if agent && !channel.memberships.exists?(principal: agent)
          warn "#{persona.key}'s life has no wakes: the pulse cannot wake her" unless PersonaLife::Wake.new(PersonaLife.new(persona)).on?
          channel.update!(pulse: config)
        end
        pulse = Irc::Pulse.new(channel)
        abort "#{channel.name} has no pulse" if channel.pulse.nil?
        turns = pulse.rotate? ? "in turn by #{pulse.hosts.map(&:key).join(', ').presence || 'nobody yet'}" : "by #{channel.pulse['host']}"
        puts "#{channel.name}: hosted #{turns}, " +
             Irc::Pulse::DEFAULTS.keys.map { |key| "#{key} #{pulse.setting(key)}" }.join(", ")
        puts "  last: #{channel.pulse_state['last_at'] || 'never'}#{" (#{channel.pulse_state['reason']})" if channel.pulse_state['reason']}"
        puts "  now: #{pulse.reason || 'the room is fine, or the pulse is resting'}"
        own = channel.seeds.waiting.where.not(meant_for_id: nil).joins(:meant_for).group("principals.name").count
        puts "  tray: #{channel.seeds.waiting.count} waiting#{" (#{own.map { |nick, n| "#{n} for #{nick}" }.join(', ')})" if own.any?}, " \
             "#{channel.seeds.where.not(taken_at: nil).count} taken"
      end
    end

    desc "The channels and DMs on hob's IRC: realm, who is in each, how much has been said, when last"
    task channels: :environment do
      Clearance.with("intimate") do
        rows = IrcChannel.order(:kind, :name).includes(:members)
        puts "nobody has opened a channel" if rows.empty?
        rows.each do |channel|
          last = channel.lines.maximum(:created_at)
          puts "#{channel.name.ljust(28)} #{channel.realm.ljust(10)} #{channel.lines.spoken.count.to_s.rjust(6)} lines  " \
               "#{last ? last.utc.iso8601 : 'silent'}  #{Irc.nicks(channel).join(', ')}" \
               "#{channel.topic.present? ? "  | #{channel.topic}" : ''}"
        end
      end
    end

    desc "Read a channel or a DM as a person, oldest first: bin/rails \"hob:irc:log[#garden,100]\"; a DM is its two nicks: " \
         "\"hob:irc:log[meluzina+skipsy]\""
    task :log, [ :target, :limit ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:irc:log[#channel or nick+nick,limit]\"" if args[:target].blank?

      Clearance.with("intimate") do
        name = args[:target].include?("+") ? args[:target].split("+").map(&:strip).sort.join(",") : args[:target].downcase
        channel = IrcChannel.find_by(name: name) or abort "there is no #{args[:target]}"
        lines = channel.lines.order(id: :desc).limit((args[:limit].presence || 100).to_i).to_a.reverse
        puts "#{channel.name} (#{channel.realm})#{channel.topic.present? ? ": #{channel.topic}" : ''}"
        puts lines.any? ? lines.map(&:to_log) : "nothing has been said"
      end
    end
  end

  desc "Register (or retune) a model provider. bin/rails \"hob:provider[openrouter,openai_compat,HOB_OPENROUTER_KEY," \
       "https://openrouter.ai/api/v1]\" (the env var's name, never the key; base_url for openai_compat)"
  task :provider, [ :slug, :kind, :api_key_env, :base_url ] => :environment do |_task, args|
    abort "usage: bin/rails \"hob:provider[slug,anthropic|openai_compat|gemini,API_KEY_ENV,base_url]\"" if args[:api_key_env].blank?

    provider = Provider.find_or_initialize_by(slug: args[:slug])
    provider.update!(kind: args[:kind], config: { "api_key_env" => args[:api_key_env], "base_url" => args[:base_url].presence }.compact)
    puts "#{provider.slug} (#{provider.kind}#{provider.config['base_url'] ? " at #{provider.config['base_url']}" : ''}): " \
         "#{provider.available? ? 'available' : "unavailable until #{provider.config['api_key_env']} is set"}"
  end

  desc "Make (or replace) a model role with one link: bin/rails \"hob:role[grok,openrouter,x-ai/grok-4.5]\" " \
       "PARAMS='{\"max_tokens\":4096}'. A model is a role, never code (README)"
  task :role, [ :role, :provider, :model ] => :environment do |_task, args|
    abort "usage: bin/rails \"hob:role[role,provider,model]\" PARAMS=" if args[:model].blank?

    provider = Provider.find_by(slug: args[:provider]) or abort "no provider #{args[:provider]} (hob:provider makes one)"
    link = { "provider" => provider.slug, "model" => args[:model] }
    link["params"] = JSON.parse(ENV["PARAMS"]) if ENV["PARAMS"].present?
    role = ModelRole.find_or_initialize_by(role: args[:role])
    role.update!(chain: [ link ])
    puts "#{role.role}: #{provider.slug}/#{args[:model]}#{link['params'] ? " #{link['params'].to_json}" : ''}" \
         "#{provider.available? ? '' : " (#{provider.slug} is unavailable: #{provider.config['api_key_env']} is not set)"}"
  end

  desc "The model roles and what each resolves to"
  task roles: :environment do
    ModelRole.order(:role).each do |role|
      puts "#{role.role.ljust(22)} #{role.chain.map { |l| "#{l['provider']}/#{l['model']}" }.join(' → ')}"
    end
  end

  desc "Make (or retitle) a show hob produces (CASTS.md) and print its feed's address: " \
       "bin/rails \"hob:cast[briefing,The Morning Hob,personal]\" DESCRIPTION=... CONFIG='{\"minutes\":6}'"
  task :cast, [ :slug, :title, :realm ] => :environment do |_task, args|
    abort "usage: bin/rails \"hob:cast[slug,title,realm]\" DESCRIPTION= CONFIG=" if args[:slug].blank?

    top = Realm.order(rank: :desc).pick(:slug)
    Clearance.with(top) do
      cast = Cast.find_or_initialize_by(slug: args[:slug])
      abort "a new cast needs a title" if cast.new_record? && args[:title].blank?
      cast.title = args[:title] if args[:title].present?
      cast.realm = args[:realm].presence || "personal" if cast.new_record?
      cast.description = ENV["DESCRIPTION"] if ENV["DESCRIPTION"].present?
      cast.config = cast.config.merge(JSON.parse(ENV["CONFIG"])).compact if ENV["CONFIG"].present?
      cast.save!
      base = ENV["HOB_CLIENT_URL"].presence&.chomp("/") || "http://localhost:3000"
      puts "#{cast.slug} (#{cast.realm}): #{cast.title}"
      puts "  hosts   #{cast.hosts.map { |h| "#{h['name']} (#{h['voice_id']})" }.join(', ')}"
      puts "  feed    #{Casts::Feed.url(cast, base)}"
      puts "  voice   #{Voice.available? ? 'ready' : 'unavailable: is ELEVENLABS_API_KEY set?'}"
      puts "  mixer   #{Casts::Mixer.available? ? 'ready' : 'unavailable: ffmpeg is not installed'}"
    end
  end

  desc "The casts, their latest episodes, and what is failing"
  task casts: :environment do
    Clearance.with(Realm.order(rank: :desc).pick(:slug)) do
      Cast.order(:slug).each do |cast|
        puts "#{cast.slug} (#{cast.realm}): #{cast.title}"
        cast.episodes.newest.limit(5).each do |episode|
          length = episode.duration_ms ? format("%d:%02d", *(episode.duration_ms / 1000).divmod(60)) : "-"
          puts "  #{episode.edition.ljust(12)} #{episode.status.ljust(8)} #{length.rjust(6)}  #{episode.title.truncate(60)}" \
               "#{episode.error ? "\n    #{episode.error}" : ''}"
        end
      end
    end
  end

  namespace :persona do
    desc "Let a persona ask the sentinel as an agent, in her own turns (MELUZINA.md, \"Her agent\"): " \
         "bin/rails \"hob:persona:agent[meluzina,meluzina]\"; no agent unlinks"
    task :agent, [ :persona, :agent ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:persona:agent[persona,agent]\"" if args[:persona].blank?

      persona = Persona.find_by!(key: args[:persona])
      tools = persona.tools.to_h.except("agent")
      tools["agent"] = args[:agent] if args[:agent].present?
      persona.update!(tools: tools)
      agent = args[:agent].presence
      puts agent ? "#{persona.key} asks the sentinel as #{agent} (at most #{Principal.find_by!(name: agent).max_clearance})" :
                   "#{persona.key} has no agent"
    end

    desc "Give a persona an agent of its own that is on hob's IRC and nothing else (IRC.md, \"A persona of its own\"): " \
         "bin/rails \"hob:persona:enlist[kat-celestia,celestia,intimate]\" PER_HOUR=12 FLOOR=intimate|none. " \
         "Makes the agent (never borrows one), links it, allows irc.* with a per-hour limit; the floor defaults to " \
         "the clearance. Re-running retunes it, keeping the limit unless PER_HOUR is given"
    task :enlist, [ :persona, :nick, :clearance ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:persona:enlist[persona,nick,clearance]\" PER_HOUR= FLOOR=" if args[:nick].blank?

      persona = Persona.find_by!(key: args[:persona])
      clearance = args[:clearance].presence || "household"
      Realm.rank_of(clearance)
      linked = persona.tools.to_h.stringify_keys["agent"]
      agent = Principal.find_by(name: args[:nick])
      if agent && linked != agent.name
        abort "#{agent.name} already exists#{linked.present? ? " and #{persona.key} acts as #{linked}" : ''}; enlist makes " \
              "an agent of the persona's own, never lends one (hob:persona:agent links an existing one by hand)"
      end
      abort "#{persona.key} already acts as #{linked}; enlist under that nick or unlink it first" if agent.nil? && linked.present?

      floor = ENV["FLOOR"] == "none" ? nil : (ENV["FLOOR"].presence || clearance)
      ActiveRecord::Base.transaction do
        agent ||= Principal.new(name: args[:nick], kind: "agent")
        agent.update!(max_clearance: clearance, irc_floor: floor)
        persona.update!(tools: persona.tools.to_h.merge("agent" => agent.name))
        rule = SentinelPolicy.find_or_initialize_by(principal: agent, capability: "irc.*")
        per_hour = ENV["PER_HOUR"].presence&.to_i || rule.limits.to_h["per_hour"] || 12
        rule.update!(effect: "allow", limits: rule.limits.to_h.merge("per_hour" => per_hour))
      end
      puts "#{persona.key} is #{agent.name} on IRC: cleared #{agent.max_clearance}, " \
           "#{floor ? "heard at #{floor} and above" : 'heard anywhere'}, irc.* allowed " \
           "#{SentinelPolicy.find_by(principal: agent, capability: 'irc.*').limits['per_hour']}/hour"
      puts "it has no key and needs none: it speaks in its persona's life beats. hob:irc:invite puts it in a channel"
    end

    desc "Where a persona's whispers land (PersonaLife): her home conversation, the one a bridge follows. " \
         "bin/rails \"hob:persona:home[meluzina,<conversation id>]\"; no id lists her recent chat conversations"
    task :home, [ :persona, :conversation ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:persona:home[persona,conversation id]\"" if args[:persona].blank?

      Clearance.with("intimate") do
        persona = Persona.find_by!(key: args[:persona])
        abort "#{persona.key} has no life; push one first" if persona.life.blank?

        if args[:conversation].blank?
          Conversation.where(kind: "chat").order(updated_at: :desc).limit(10).each do |c|
            puts "#{c.id}  #{c.surface}  #{c.realm}  #{c.updated_at.utc.iso8601}  #{c.title}"
          end
          next
        end

        conversation = Conversation.find(args[:conversation])
        persona.update!(life: persona.life.merge("home" => conversation.id))
        puts "#{persona.key} whispers into #{conversation.id} (#{conversation.surface}, #{conversation.realm}); " \
             "dial #{PersonaLife.new(persona).dial}"
      end
    end

    desc "Call a persona's visit over now and fold what is unfolded of her home conversation into her memory " \
         "(MELUZINA.md, \"The fold\"): bin/rails \"hob:persona:fold[meluzina]\". GUIDANCE=\"...\" is a note on how " \
         "this stretch is to be kept, read by this fold only. ROOM=<conversation> folds one of her rooms instead. Prints what she kept."
    task :fold, [ :persona ] => :environment do |_task, args|
      persona = Persona.find_by(key: args[:persona]) or abort "usage: bin/rails \"hob:persona:fold[persona]\""
      life = PersonaLife.new(persona)
      room = ENV["ROOM"].presence && (life.rooms.find { |r| r.id == ENV["ROOM"] } or abort "#{ENV['ROOM']} is not a room of hers")
      abort "#{persona.key} has no fold, or no home conversation to fold" unless PersonaLife::Fold.new(life, room: room).configured?

      folds = 0
      # A long backlog takes several folds; each reads on from the last.
      while (result = PersonaLife::Fold.new(life, room: room).run!(close: true, guidance: ENV["GUIDANCE"].presence))
        folds += 1
        puts "folded #{result.nodes} lines through #{result.through.content_hash[0, 8]}"
        result.kept.each { |memory| puts "  kept: #{memory.body}" }
        puts "  where things stand: #{result.stand.body}"
      end
      puts "nothing unfolded, or she did not answer in the shape asked" if folds.zero?
    end

    desc "Run one beat of a persona's life now, whatever the odds: bin/rails \"hob:persona:beat[meluzina]\""
    task :beat, [ :persona ] => :environment do |_task, args|
      # A wrong key used to run whoever else was due and then fail; an
      # agent's nick (ass_istant) is not its persona's key (kat-ass-istant).
      living = PersonaLife.living.to_a
      persona = living.find { |p| p.key == args[:persona] } ||
                living.find { |p| p.tools.to_h.stringify_keys["agent"] == args[:persona] }
      abort "no living persona #{args[:persona].inspect}; one of: #{living.map(&:key).sort.join(', ')}" if persona.nil?

      PersonaLifeJob.perform_now(force: persona.key)
      life = PersonaLife.new(persona)
      Clearance.with(life.realm) { puts JSON.pretty_generate(life.as_json.except("diary").merge("diary" => life.as_json["diary"].last(1))) }
    end

    desc "Run one dream of a persona's by hand (a trial; MELUZINA.md, \"Dreams\"): " \
         "bin/rails \"hob:persona:dream[meluzina,early]\" or [meluzina,late]. SEED=residue|old|none, " \
         "REALM=<one her life is kept at>, LEVEL=low|medium|high (the late dream's dose), INTENTION=\"...\". " \
         "Prints how it went, never what was in it."
    task :dream, [ :persona, :style ] => :environment do |_task, args|
      living = PersonaLife.living.to_a
      persona = living.find { |p| p.key == args[:persona] } ||
                living.find { |p| p.tools.to_h.stringify_keys["agent"] == args[:persona] }
      abort "no living persona #{args[:persona].inspect}; one of: #{living.map(&:key).sort.join(', ')}" if persona.nil?

      begin
        report = PersonaLife::Dream.new(PersonaLife.new(persona), style: args[:style].presence || "early", seed: ENV["SEED"],
                                        realm: ENV["REALM"], level: ENV["LEVEL"], intention: ENV["INTENTION"]).run!
      rescue PersonaLife::Invalid => e
        abort e.message
      end
      abort "#{persona.key} is in a beat right now; try again in a minute" if report == :busy

      puts JSON.pretty_generate(report.as_json)
    end

    desc "Whether a persona is asleep, or put her under or wake her by hand (MELUZINA.md, \"The night\"): " \
         "bin/rails \"hob:persona:sleep[meluzina]\" shows it; [meluzina,nap|normal|long] puts her under " \
         "(INTENTION=\"...\"); [meluzina,wake] wakes her; [meluzina,tick] runs the night's clock once. " \
         "Prints that she sleeps and how many dreams, never the night's plan."
    task :sleep, [ :persona, :act ] => :environment do |_task, args|
      persona = Persona.find_by(key: args[:persona])
      abort "no persona #{args[:persona].inspect}" if persona.nil?
      abort "#{persona.key}'s life has no sleep (life.sleep)" unless PersonaLife::Sleep.offered?(persona)

      life = PersonaLife.new(persona)
      sleep = life.sleep
      begin
        case args[:act].presence
        when nil then nil
        when "wake" then sleep.wake!(reason: "message", by: "hand")
        when "tick" then puts "tick: #{life.exclusively { sleep.tick!(life) }.inspect}"
        else sleep.fall_asleep!(hint: args[:act], intention: ENV["INTENTION"])
        end
      rescue PersonaLife::Invalid => e
        abort e.message
      end
      puts JSON.pretty_generate(PersonaLife::Sleep.of(persona.reload).as_json)
    end
  end
end

namespace :hob do
  namespace :intentions do
    desc "Have an agent judge last week's intentions every Monday (INTENTIONS.md). " \
         "bin/rails \"hob:intentions:watch[skipsy]\" CRON='0 8 * * 1' TZ_NAME=America/Los_Angeles REALM=household"
    task :watch, [ :judge ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:intentions:watch[judge]\"" if args[:judge].blank?

      Clearance.with("intimate") do
        options = { cron: ENV["CRON"].presence, time_zone: ENV["TZ_NAME"].presence, realm: ENV["REALM"].presence }.compact
        schedule = Intentions.watch!(judge: Principal.find_by!(name: args[:judge]), **options)
        puts "#{schedule.name}: #{schedule.cron} (#{schedule.time_zone}) → #{schedule.assignee.name}, next #{schedule.next_fire_at&.utc&.iso8601}"
      end
    end

    desc "Add somewhere a broken week's stake is paid, or enable/disable one (INTENTIONS.md). " \
         "bin/rails \"hob:intentions:recipient[name,https://secure.example.org/donate]\" TITLE='Example PAC' " \
         "DOMAINS=pay.example.com,example.org YEARLY_CAP=200 ENABLED=0|1 REALM=household BY=jenner"
    task :recipient, [ :name, :url ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:intentions:recipient[name,url]\" TITLE=..." if args[:name].blank?

      Clearance.with("intimate") do
        attrs = { "name" => args[:name], "url" => args[:url].presence, "title" => ENV["TITLE"].presence, "note" => ENV["NOTE"].presence,
                  "realm" => ENV["REALM"].presence }.compact
        attrs["domains"] = ENV["DOMAINS"].split(",") if ENV.key?("DOMAINS")
        attrs["yearly_cap"] = ENV["YEARLY_CAP"].presence if ENV.key?("YEARLY_CAP")
        attrs["enabled"] = ENV["ENABLED"] != "0" if ENV.key?("ENABLED")
        by = Principal.find_by!(name: ENV.fetch("BY") { Principal.where(kind: "human").order(:id).pick(:name) })
        made = Intentions::Stakes.recipient_set(attrs, by: by)
        puts "#{made['created'] ? 'added' : 'updated'}: #{made['recipient'].to_json}"
      rescue Intentions::Error => e
        abort e.message
      end
    end

    desc "Stakes: whether hob is armed, who pays, the recipients, and every stake owed or settled"
    task stakes: :environment do
      Clearance.with("intimate") do
        stakes = Intentions::Stakes
        puts "armed: #{stakes.armed?} (card #{stakes.card['number'].present? ? 'set' : 'not set'}, weekly cap #{stakes.weekly_cap.to_f})  " \
             "payer: #{stakes.payer&.name || 'nobody (hob:intentions:watch)'}"
        wallet = Intentions::Burn.wallet
        burn = if wallet.nil? then "not armed (HOB_STAKE_BURN_KEY; a stake no form takes is defaulted)"
        elsif wallet["error"] then "#{wallet['address']} (#{wallet['error']})"
        else "#{wallet['address']} holds #{wallet['usdc'].to_f} USDC and #{wallet['eth'].to_f} ETH on Base"
        end
        puts "burn: #{burn}"
        StakeRecipient.order(:name).each do |r|
          puts "  #{r.name.ljust(20)} #{r.enabled? ? 'on ' : 'off'} #{r.url}  domains: #{r.domains.join(', ')}#{"  cap #{r.yearly_cap.to_f}/yr" if r.yearly_cap}"
        end
        IntentionVerdict.where.not(stake_state: "none").includes(:intention).order(:created_at).each do |v|
          puts "#{v.id}  #{v.intention.name.ljust(16)} #{v.week}  #{v.stake_owed.to_f} #{v.terms['currency']}  #{v.stake_state.ljust(9)} " \
               "#{"due #{v.stake_due_at.utc.iso8601}" if v.owed?}#{" disputed" if v.disputed? && v.owed?}#{" → #{v.stake_recipient}" if v.stake_recipient}"
        end
      end
    end

    desc "A new key for the burn wallet (INTENTIONS.md, \"Burning it\"): set it as HOB_STAKE_BURN_KEY, then fund the address"
    task burn_wallet: :environment do
      key = Evm::Key.generate
      puts "address:            #{key.address}"
      puts "HOB_STAKE_BURN_KEY: #{key.private_hex}"
      puts "Fund the address on Base with USDC and a little ETH for gas. Whoever holds the key can spend the wallet."
    end

    desc "Every intention: its terms this week, what is waiting, and the latest verdicts"
    task list: :environment do
      Clearance.with("intimate") do
        listed = Intentions.list("ended" => ENV["ENDED"] == "1")
        puts "no intentions" if listed["intentions"].empty?
        listed["intentions"].each do |i|
          line = "#{i['direction'].tr('_', ' ')} #{i['threshold']} #{i['unit']}, stake #{i['stake']} #{i['currency']}"
          puts "#{i['name'].ljust(20)} #{i['whose'].ljust(10)} #{line}  witnesses: #{i['witnesses'].join(', ')}#{'  DUE' if i['due']}\n    #{i['title']}"
          Array(i["pending"]).each { |p| puts "    from #{p['in_force_from']}: #{p.except('in_force_from').to_json}" }
          i["verdicts"].each { |v| puts "    #{v['week']}  #{v['outcome'].ljust(10)} #{v['value'] || '-'}  owed #{v['stake_owed']} (#{v['stake_state']})  by #{v['judged_by']}" }
        end
      end
    end
  end
end

namespace :hob do
  namespace :metrics do
    desc "Define (or change) a metric as a person (METRICS.md). bin/rails \"hob:metrics:define[groceries]\" TITLE='Grocery spending' " \
         "UNIT=USD MEASURE='...' BETTER=lower AGGREGATE=sum PERIOD=month TARGET=900 (TARGET=none drops it) TOLERANCE= REALM=household " \
         "OWNER=jenner RETIRED=1 (RETIRED=0 counts it again)"
    task :define, [ :name ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:metrics:define[name]\" TITLE= UNIT= MEASURE= BETTER=lower|higher|near" if args[:name].blank?

      Clearance.with("intimate") do
        Current.set(clearance: "intimate") do
          attrs = { "name" => args[:name] }
          %w[title unit measure better aggregate period realm].each { |key| attrs[key] = ENV[key.upcase] if ENV[key.upcase].present? }
          attrs["target"] = ENV["TARGET"] == "none" ? nil : ENV["TARGET"] if ENV["TARGET"].present?
          attrs["tolerance"] = ENV["TOLERANCE"] if ENV["TOLERANCE"].present?
          attrs["retired"] = ENV["RETIRED"] == "1" if ENV["RETIRED"].present?
          attrs["realm"] ||= "household" unless Metric.exists?(name: args[:name])
          result = Metrics.define(attrs, owner: Principal.find_by!(name: ENV["OWNER"].presence || "jenner"))
          metric = result["metric"]
          did = result["created"] ? "made" : (result["changed"].any? ? "changed #{result['changed'].join(', ')}" : "unchanged")
          puts "#{metric['name']}: #{did}; #{metric['unit']}, #{metric['aggregate']} by the #{metric['period']}, #{metric['better']} is better" \
               "#{", target #{metric['target']}" if metric['target']}, realm #{metric['realm']}, whose #{metric['whose']}"
        rescue Metrics::Error => e
          abort "#{e.class.name.demodulize.downcase}: #{e.message}"
        end
      end
    end

    desc "Report one reading as a person. bin/rails \"hob:metrics:record[groceries,84.12]\" AT=2026-12-24 NOTE='Co-op' SOURCE= BY=jenner"
    task :record, [ :name, :value ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:metrics:record[name,value]\" AT= NOTE= SOURCE= BY=" if args[:name].blank? || args[:value].blank?

      Clearance.with("intimate") do
        attrs = { "metric" => args[:name], "value" => args[:value], "at" => ENV["AT"].presence, "note" => ENV["NOTE"].presence,
                  "source" => ENV["SOURCE"].presence }.compact
        writer = Metrics::Writer.new(principal: Principal.find_by!(name: ENV["BY"].presence || "jenner"), surface: "rake")
        result = Metrics.record(attrs, by: writer)
        point = result["points"].first
        puts "#{result['metric']}: #{point['value']} #{result['unit']} at #{point['at']} (#{result['changed'].positive? ? 'written' : 'unchanged'})" \
             "#{"; this #{result.dig('this', 'from')} so far: #{result.dig('this', 'value')}" if result['this']}"
      rescue Metrics::Error => e
        abort "#{e.class.name.demodulize.downcase}: #{e.message}"
      end
    end

    desc "Every metric and how it stands: this period so far, the last full one, the one before, and the trend. RETIRED=1 includes retired ones"
    task list: :environment do
      Clearance.with("intimate") do
        listed = Metrics.list("retired" => ENV["RETIRED"] == "1")
        puts "no metrics" if listed["metrics"].empty?
        listed["metrics"].each do |m|
          target = m["target"] ? ", target #{m['target']}" : ""
          puts "#{m['name'].ljust(20)} #{m['whose'].ljust(10)} #{m['unit']}, #{m['aggregate']} by the #{m['period']}, #{m['better']} is better#{target}" \
               "#{'  RETIRED' if m['retired_at']}\n    #{m['title']}"
          %w[this last before].each do |which|
            period = m[which] or next
            verdict = period["on_target"].nil? ? "" : (period["on_target"] ? "  on target" : "  OFF TARGET")
            puts "    #{which.ljust(6)} #{period['from']}  #{period['value']} #{m['unit']} (#{period['points']} points)#{'  so far' if period['partial']}#{verdict}"
          end
          puts "    trend  #{m['trend']}" if m["trend"]
        end
      end
    end
  end
end
