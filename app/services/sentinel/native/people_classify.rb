module Sentinel
  module Native
    # people.classify: a person, or a service. An agent's own call to make,
    # because it closes nothing: a service's loops leave the list and come
    # back if it is called a person again.
    class PeopleClassify < PeopleHandler
      CAPABILITY = {
        "name" => "people.classify",
        "description" => "Say whether someone is a person or a service: a business, a bank, a delivery or alert line " \
                         "texting from what looks like a phone number. `person` takes their id (from people.list) or a " \
                         "number or address they use. A service opens no loops, and the loops already open on it leave " \
                         "people.loops and the morning show; they stay open, so classifying them a person again brings " \
                         "them back. Nothing is dismissed. The change is kept as a note with your reason. Returns " \
                         "{ person: #{PERSON_JSON}, changed, open_loops }.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "person" => PERSON,
            "as" => { "enum" => People::CLASSES, "description" => "service: not a person, never owed an answer; person: someone who is" },
            "reason" => REASON
          },
          "required" => %w[person as reason],
          "additionalProperties" => false
        }
      }.freeze

      def call
        People.classify(arguments, by: writer)
      end
    end
  end
end
