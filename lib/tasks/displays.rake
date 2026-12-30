# The household's e-ink displays (DISPLAY.md, "People: admin and API").
namespace :hob do
  namespace :display do
    def display_task_person(name)
      Principal.find_by(name: name.presence || "jenner", kind: "human") or abort "no person #{name.presence || 'jenner'}"
    end

    def display_task_find(name)
      Display.find_by(name: name) || Display.find_by(friendly_id: name.to_s.upcase) or abort "no display #{name}"
    end

    def display_task_base
      ENV["HOB_CLIENT_URL"].presence&.chomp("/") || "https://<hob>"
    end

    desc "List displays: bin/rails hob:display:list"
    task list: :environment do
      Clearance.with(Displays.top_realm) do
        Display.order(:status, :name).each do |d|
          seen = d.last_seen_at ? "seen #{d.last_seen_at.in_time_zone(Displays.zone).strftime('%b %-d %-H:%M')}" : "never seen"
          puts [ d.label, d.status, d.model, d.roles.join("+"), d.realm, "#{d.width}x#{d.height}@#{d.rotate}", seen,
                 d.battery_mv && "#{d.battery_mv} mV", d.rotation.map { |s| "#{s['board']}:#{s['seconds']}" }.join(" ").presence ].compact.join("  ")
          puts "  in a browser: #{display_task_base}/displays/#{d.token}/live" if d.screen? && !d.revoked?
        end
      end
    end

    desc "Adopt a pending TRMNL by the code on its screen: bin/rails \"hob:display:adopt[ABC123,desk-trmnl,personal,jenner]\""
    task :adopt, [ :code, :name, :realm, :owner ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:display:adopt[code,name,realm=household,owner=jenner]\"" if args[:code].blank? || args[:name].blank?

      Clearance.with(Displays.top_realm) do
        display = Displays.adopt!(friendly_id: args[:code], name: args[:name], realm: args[:realm].presence || "household",
                                  owner: display_task_person(args[:owner]))
        puts "#{display.name}: adopted (#{display.realm}). Its rotation is empty, so it shows the clock; set one with hob:display:rotation."
      end
    end

    desc "Register an Xteink running salver and print the salver.json for its card: " \
         "bin/rails \"hob:display:salver[desk-x4pro,xteink_x4pro,personal,jenner]\" ROTATE=90 ROLES=screen,reader MAX_SLEEP=300"
    task :salver, [ :name, :model, :realm, :owner ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:display:salver[name,model,realm=household,owner=jenner]\" (models: #{Display::MODELS.keys.grep(/xteink/).join(', ')})" if args[:name].blank? || args[:model].blank?

      Clearance.with(Displays.top_realm) do
        display = Displays.register_salver!(name: args[:name], model: args[:model], realm: args[:realm].presence || "household",
                                            owner: display_task_person(args[:owner]), roles: ENV["ROLES"]&.split(","),
                                            rotate: ENV["ROTATE"]&.to_i, max_sleep: ENV["MAX_SLEEP"]&.to_i)
        puts "#{display.name}: #{display.roles.join('+')}, #{display.width}x#{display.height} rotated #{display.rotate}, wakes at most every #{display.max_sleep}s"
        puts "salver.json: #{JSON.generate('url' => "#{display_task_base}/salver/#{display.token}")}"
        puts "OPDS shelf:  #{display_task_base}/salver/#{display.token}/opds" if display.reader?
      end
    end

    desc "Turn a screen the way it hangs (0, 90, 180 or 270 clockwise): bin/rails \"hob:display:turn[fridge,90]\""
    task :turn, [ :name, :rotate ] => :environment do |_task, args|
      Clearance.with(Displays.top_realm) do
        display = Displays.configure!(display_task_find(args[:name]), rotate: args[:rotate])
        puts "#{display.label}: laid out at #{display.width}x#{display.height}, turned #{display.rotate}"
      end
    end

    desc "Define or change a board: bin/rails \"hob:display:board[calendar,view,personal,jenner]\" CONFIG='{\"view\":\"calendar\"}' STALE_AFTER=600"
    task :board, [ :name, :kind, :realm, :owner ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:display:board[name,kind,realm=household,owner=jenner]\" CONFIG='{...}'" if args[:name].blank?

      Clearance.with(Displays.top_realm) do
        board = DisplayBoard.find_or_initialize_by(name: args[:name])
        board.kind = args[:kind] if args[:kind].present?
        board.realm = args[:realm].presence || board.realm || "household"
        board.owner = display_task_person(args[:owner]) if board.owner.nil? || args[:owner].present?
        board.config = JSON.parse(ENV["CONFIG"]) if ENV["CONFIG"]
        board.stale_after = ENV["STALE_AFTER"].to_i if ENV["STALE_AFTER"]
        board.save!
        puts "#{board.name}: #{board.kind}, #{board.realm}, stale after #{board.stale_after}s"
      end
    end

    desc "Set a screen's rotation: bin/rails \"hob:display:rotation[desk-trmnl]\" ROTATION='[{\"board\":\"calendar\",\"seconds\":300}]'"
    task :rotation, [ :display ] => :environment do |_task, args|
      abort "usage: bin/rails \"hob:display:rotation[display]\" ROTATION='[...]'" if args[:display].blank? || ENV["ROTATION"].blank?

      Clearance.with(Displays.top_realm) do
        display = Displays.set_rotation!(display_task_find(args[:display]), JSON.parse(ENV["ROTATION"]))
        puts "#{display.name}: #{display.rotation.map { |s| "#{s['board']}:#{s['seconds']}" }.join(' ')}"
      end
    end

    desc "Draw what a screen shows now and write it to tmp/: bin/rails \"hob:display:frame[desk-trmnl]\""
    task :frame, [ :display ] => :environment do |_task, args|
      Clearance.with(Displays.top_realm) do
        display = display_task_find(args[:display])
        Clearance.with(display.realm) do
          showing = Displays.now(display)
          frame = Displays::Render.ensure!(display, showing.source)
          path = Rails.root.join("tmp", "#{display.label}.#{frame.extension}")
          File.binwrite(path, frame.bytes)
          puts "#{display.label}: #{showing.title} (#{showing.remaining}s left) → #{path}"
        end
      end
    end

    desc "Reset a display. A TRMNL goes back to pending and shows a new code at its next wake, to adopt it by again " \
         "(its /api/setup opens again too); a salver device gets a new token and URL. bin/rails \"hob:display:reset[desk-trmnl]\""
    task :reset, [ :display ] => :environment do |_task, args|
      Clearance.with(Displays.top_realm) do
        display = display_task_find(args[:display])
        if display.trmnl?
          display.update!(status: "pending", friendly_id: Display.new_friendly_id)
          puts "#{display.label}: pending; adopt it again by the code on its screen (#{display.friendly_id})"
        else
          display.rotate_token!
          puts "#{display.label}: new token; salver.json: #{JSON.generate('url' => "#{display_task_base}/salver/#{display.token}")}"
        end
      end
    end

    desc "Say who can see a display, for whoever reads what an agent would release onto it (SENTINEL.md, Releases). " \
         "bin/rails \"hob:display:audience[desk-trmnl]\" AUDIENCE='On my desk: in view on video calls, and of guests.' (AUDIENCE= clears it)"
    task :audience, [ :display ] => :environment do |_task, args|
      Clearance.with(Displays.top_realm) do
        display = display_task_find(args[:display])
        Displays.set_audience!(display, ENV["AUDIENCE"]) if ENV.key?("AUDIENCE")
        puts "#{display.label}: #{Sentinel::Native::DisplayHandler.audience(display)}"
      end
    end

    desc "Revoke a display: it is shown nothing again, and a TRMNL is told to reset. bin/rails \"hob:display:revoke[desk-trmnl]\""
    task :revoke, [ :display ] => :environment do |_task, args|
      Clearance.with(Displays.top_realm) do
        display = display_task_find(args[:display])
        display.update!(status: "revoked")
        puts "#{display.label}: revoked"
      end
    end
  end
end
