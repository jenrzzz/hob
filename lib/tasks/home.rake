namespace :hob do
  namespace :home do
    home_person = ->(name) { Principal.find_by(name: name.to_s, kind: "human") or abort "no person #{name.inspect}" }
    home_base = -> { ENV["HOB_HOME_URL"].presence&.chomp("/") || ENV["HOB_CLIENT_URL"].presence&.chomp("/") || "http://localhost:3400" }

    desc "List the homes (browser displays, HOME.md): bin/rails hob:home:list"
    task list: :environment do
      Clearance.with(Displays.top_realm) do
        Home.homes.each do |home|
          puts "#{home.name}  #{home.realm}  #{home.owner.name}  #{home_base.call}/home/#{home.name}"
          home.rotation.each { |slot| puts "  #{slot['board']}#{"  span #{slot['span']}" if slot['span']}#{"  when #{slot['when'].to_json}" if slot['when']}#{"  by #{slot['by']}" if slot['by']}" }
        end
      end
    end

    desc "Make a home, a page in a browser: bin/rails \"hob:home:create[desk-home,personal,jenner]\""
    task :create, [ :name, :realm, :owner ] => :environment do |_task, args|
      Clearance.with(Displays.top_realm) do
        home = Displays.register_browser!(name: args[:name], realm: args[:realm].presence || "personal", owner: home_person.call(args[:owner]))
        puts "#{home.name} (#{home.realm}): #{home_base.call}/home/#{home.name}"
      end
    rescue ActiveRecord::RecordInvalid => e
      abort e.record.errors.full_messages.join("; ")
    end

    desc "Lay a home out, boards in order, each a name or { board, span, when }: " \
         "bin/rails \"hob:home:layout[desk-home]\" LAYOUT='[\"calendar\",{\"board\":\"fleet\",\"span\":2}]'"
    task :layout, [ :name ] => :environment do |_task, args|
      Clearance.with(Displays.top_realm) do
        slots = JSON.parse(ENV.fetch("LAYOUT")).map do |slot|
          slot = { "board" => slot } if slot.is_a?(String)
          { "seconds" => Displays::ROTATE_SECONDS }.merge(slot) # a home shows every slot at once; seconds is only the rotation's shape
        end
        home = Displays.set_rotation!(Home.find!(args[:name]), slots)
        puts "#{home.name}: #{home.rotation.map { |slot| slot['board'] }.join(', ')}"
      end
    rescue Displays::Error, Home::NotFound, JSON::ParserError, KeyError => e
      abort e.message
    end
  end
end
