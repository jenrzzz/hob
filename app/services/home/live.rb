module Home
  # What a home reads of the world outside hob: the calendar and the todos,
  # each a call to a backend that takes seconds (HOME.md, "Fast"). A page
  # never waits for one. It is handed the last answer, however old, and when
  # that is older than FRESH the backend is asked again behind it, so the
  # page's next look has the new one. The first time, there is no answer yet:
  # the cell says it is reading and the page looks again shortly.
  #
  #   Home::Live.read(widget, now)   → { data } | { pending: true } | { failed: true }
  #   Home::Live.completed(id)       → a todo ticked off leaves every kept answer now
  #
  # An answer is kept by what was asked, the clearance it was asked at, and
  # the day, so nobody is handed what a higher clearance read. Answers live
  # in Rails.cache: in the web container, gone with it.
  module Live
    FRESH = 60          # seconds an answer is handed over without asking again
    KEEP = 12.hours     # and how long it is kept at all
    ASKING = 45         # seconds one asking stands before another may start
    KINDS = %w[calendar todos].freeze
    INDEX = "home/live/keys".freeze

    class << self
      # Tests swap these: where answers are kept, whether anything is kept at
      # all, and what runs an asking.
      attr_writer :store, :inline, :runner

      def store
        @store || Rails.cache
      end

      # Inline, every read asks the backend and waits, as an e-ink board does.
      def inline?
        @inline.nil? ? Rails.configuration.x.home_inline.present? : @inline
      end

      def read(widget, now)
        return Displays::Widgets.data(widget, now) if inline?

        # The connection's clearance, which Displays::Render.capped lowered to
        # the display's: not the request's, which is the person's own.
        realm = ActiveRecord::Base.connection.select_value("SELECT current_setting('app.clearance', true)")
        key = key(widget, realm, now)
        entry = store.read(key)
        ask(key, widget, realm) if entry.nil? || entry[:at] < now.to_f - FRESH
        entry&.fetch(:data) || { pending: true }
      end

      # The todo is gone from what the page shows at once, and each answer it
      # was in is asked for again at the next look. An asking already out
      # when this happened read the list as it was, so its answer is dropped.
      def completed(id)
        return if inline?

        Array(store.read(INDEX)).each do |key|
          entry = store.read(key) or next
          todos = entry.dig(:data, :todos) or next
          data = entry[:data].merge(todos: todos.reject { |todo| todo[:id] == id })
          store.write(key, { at: 0, changed: Time.current.to_f, data: data }, expires_in: KEEP)
        end
      end

      private

      def key(widget, realm, now)
        asked = Digest::SHA256.hexdigest(widget.except("title", "span").sort.to_json)[0, 24]
        "home/live/#{widget['type']}/#{realm}/#{now.to_date.iso8601}/#{asked}"
      end

      def ask(key, widget, realm)
        return if store.read("#{key}/asking")

        store.write("#{key}/asking", true, expires_in: ASKING)
        remember(key)
        runner.call { answer(key, widget, realm) }
      end

      # A backend that cannot answer leaves the last answer standing; with no
      # last answer, the cell says so until one comes.
      def answer(key, widget, realm)
        began = Time.current
        data = begin
          Clearance.with(realm) { Displays::Widgets.data(widget, began.in_time_zone(Displays.zone)) }
        rescue Calendars::Error, Todos::Error => e
          Rails.logger.warn("[home] #{widget['type']}: #{e.message}")
          nil
        end
        was = store.read(key)
        return if was && was[:changed].to_f >= began.to_f

        data ||= was&.fetch(:data) || { failed: true }
        store.write(key, { at: data[:failed] ? 0 : Time.current.to_f, data: data }, expires_in: KEEP)
      ensure
        store.delete("#{key}/asking")
      end

      def remember(key)
        keys = Array(store.read(INDEX))
        store.write(INDEX, (keys.last(63) + [ key ]), expires_in: KEEP) unless keys.include?(key)
      end

      # One thread a process, so the askings take one database connection
      # between them however many panels a page has.
      def runner
        @runner || ->(&work) { pool.post { Rails.application.executor.wrap(&work) } }
      end

      def pool
        @pool ||= Concurrent::ThreadPoolExecutor.new(min_threads: 0, max_threads: 1, max_queue: 32, fallback_policy: :discard)
      end
    end
  end
end
