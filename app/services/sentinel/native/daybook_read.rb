module Sentinel
  module Native
    # daybook.read: where a person has been and what they were doing.
    class DaybookRead < Base
      CAPABILITY = {
        "name" => "daybook.read",
        "description" => "Read the log a person's phone keeps of their days: each `stay` at a place they named (or \"somewhere " \
                         "unnamed\", or \"away\"), each `trip` between and how they went, `workout`, `sleep`, `music` (its songs " \
                         "in details), `game`, `computer` (the apps they used on it, in details), and `gap`, time nothing is known of. Newest first. With `place` or `activity` it looks through all of it (\"when was I last at the " \
                         "dentist\"); otherwise the last 7 days. For where someone is right now, use situation.get. Returns " \
                         "{ time_zone, entries: [{ person, kind, from, to, ongoing, minutes, place, activity, details, distance_m, corrected }], " \
                         "totals: { place_minutes, activity_minutes } of those entries, truncated, notice }.",
        "kind" => "read",
        "realm" => "personal",
        "requires_named_grant" => true,
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "person" => { "type" => "string", "description" => "Whose: a person's name (jenner). Default: everyone who keeps one" },
            "from" => { "type" => "string", "description" => "A date (YYYY-MM-DD) or ISO 8601 time" },
            "to" => { "type" => "string", "description" => "A date (that day is included) or ISO 8601 time" },
            "place" => { "type" => "string", "description" => "Part of a place's name" },
            "activity" => { "type" => "string", "description" => "Part of an activity: walking, driving, a song, an artist, a game, an app, a computer's name" },
            "kind" => { "enum" => DaybookEntry::KINDS },
            "limit" => { "type" => "integer", "minimum" => 1, "maximum" => Daybook::MAX_LIMIT, "description" => "Default #{Daybook::DEFAULT_LIMIT}" }
          },
          "additionalProperties" => false
        }
      }.freeze

      def call = Daybook.read(arguments, requester: request.principal)
    end
  end
end
