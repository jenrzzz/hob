module Sentinel
  # What a person needs to see to decide a held request, beyond its raw
  # arguments: the records a delete would take, both people a merge would
  # make one, the photo a mail would send. The admin page renders the
  # per-kind hashes (#records, #people, ...); the companion app takes the same
  # thing as a #card, which it can draw without knowing the kind.
  module DecisionContext
    # Browsers render these inline from a data URI with no new dependency;
    # heic and pdf get a metadata-only placeholder there (no renderer in this stack).
    IMAGE_TYPES = %w[image/jpeg image/png image/webp].freeze
    # A phone draws heic itself.
    PHONE_IMAGE_TYPES = (IMAGE_TYPES + %w[image/heic]).freeze
    AUDIO_TYPE = "audio/mpeg".freeze

    module_function

    # A records.* request only a person may approve (RECORDS.md): the
    # collection as proposed, the schema it has beside the one asked for and
    # how many current records the new one would refuse, the record a delete
    # would take, or how much a collection delete would take with it. nil for
    # anything else.
    def records(request)
      name = request.capability.name
      return nil unless request.capability.requires_person? && name.start_with?("records.")

      args = request.arguments
      return { kind: "create" } if name == "records.collection.create"

      collection = RecordCollection.live.find_by(name: args["collection"])
      return { kind: "missing", collection: args["collection"] } if collection.nil?

      case name
      when "records.collection.update"
        context = { kind: "update", collection: collection, schema_changes: args.key?("schema") && args["schema"] != collection.schema }
        if context[:schema_changes] && args["schema"].is_a?(Hash)
          context[:refused] = begin
            ::Records.refusals(collection, schema: args["schema"]).size
          rescue StandardError => e
            "the new schema could not be checked: #{e.message}"
          end
        end
        context
      when "records.delete"
        { kind: "delete", collection: collection, record: collection.records.live.find_by(key: args["key"].to_s) }
      when "records.collection.delete"
        live = collection.records.live
        { kind: "collection_delete", collection: collection, count: live.count, last: live.maximum(:updated_at) }
      end
    end

    # A people.* request only a person may approve (PEOPLE.md): both records a
    # merge would make one, whose a handle already is, the loop a dismissal
    # would close. nil for anything else.
    def people(request)
      name = request.capability.name
      return nil unless request.capability.requires_person? && name.start_with?("people.")

      args = request.arguments
      find = lambda do |value|
        ::People.person!(value)
      rescue ::People::Error
        nil
      end
      case name
      when "people.merge" then { into: find.call(args["into"]), from: find.call(args["from"]) }
      when "people.handle.add" then { person: find.call(args["person"]), owner: find.call(args["handle"]) }
      when "people.loop.dismiss" then { loop: PeopleLoop.outstanding.find_by(id: args["loop"].to_s.delete_prefix("loop:")) }
      end
    end

    # A ward.threat.* request (THREATS.md): the threat it acts on, as the
    # ward holds it. nil for anything else.
    def ward_threat(request)
      name = request.capability.name
      return nil unless name.start_with?("ward.threat.") && name != "ward.threat.report"

      { threat: WardThreat.find_by(id: request.arguments["threat"].to_s) }
    end

    # An oidc.client.* or oidc.group.* request (OIDC.md), from its arguments alone: a page
    # that lists what is waiting should not wait on the provider. nil for
    # anything else.
    def oidc(request)
      return nil unless request.capability.name.start_with?("oidc.client.", "oidc.group.")

      args = request.arguments
      people = ->(key) { Array(args[key]).join(", ") }
      case request.capability.name
      when "oidc.group.create"
        return { "New group" => [ args["group"], args["label"] ].compact.join(" · "), "With" => people["members"].presence || "nobody yet",
                 "Then" => "It lets nobody in anywhere until an app is limited to it", "Why" => args["reason"] }
      when "oidc.group.change"
        return { "Group" => args["group"], "Adds" => people["add"], "Takes out" => people["remove"],
                 "Then" => "This changes who can sign in to every app limited to this group", "Why" => args["reason"] }
      end

      prefix = args["env_prefix"]
      if request.capability.name == "oidc.client.rotate"
        return { "Client" => args["client"], "Gives the new secret to" => "#{args['app']}, as #{prefix}_CLIENT_SECRET, and restarts it",
                 "Then" => "Every older secret of this client stops working, wherever else it is used", "Why" => args["reason"] }
      end

      unsaid = args["update"] ? "unchanged" : "not said; allowing this would fail"
      who = if args["everyone"] then "EVERYONE with an account" else Array(args["groups"]).join(", ").presence || unsaid end
      { (args["update"] ? "Changes client" : "New client") => [ args["client"], args["name"] ].compact.join(" · "), "Who may sign in" => who,
        "Sends sign-ins to" => Array(args["callbacks"]).join("\n").presence || unsaid,
        "Sets on #{args['app']}" => %w[ISSUER CLIENT_ID CLIENT_SECRET].map { |suffix| "#{prefix}_#{suffix}" }.join(", "),
        "Then" => "#{args['app']} restarts", "Why" => args["reason"] }
    end

    # A hob.mail.send_files request: the message as it would send, and for
    # each attachment its own facts and, for bytes a browser can preview
    # inline, a thumbnail built from them. Never the raw base64. nil for
    # anything else.
    def mail_send_files(request)
      return nil unless request.capability.name == "hob.mail.send_files"

      message(request).merge(attachments: attachments(request).map { |entry| attachment(entry) })
    end

    # A cast.segment.submit, as something to listen to: the cast, the
    # edition, the words, and the mp3 in a player.
    def cast_segment(request)
      return nil unless request.capability.name == "cast.segment.submit"

      bytes = decode(request.arguments["audio_base64"])
      segment(request).merge(size: bytes&.bytesize, data_uri: bytes && "data:#{AUDIO_TYPE};base64,#{Base64.strict_encode64(bytes)}")
    end

    # --- the companion app's shape -------------------------------------------

    # -> { facts: [{ label, value }], blocks: [{ label, text, code }],
    #      files: [{ index, name, media_type, size, sha256, preview, excerpt, note }], warning }
    # or nil when the arguments say it all. A file's bytes are at #media. What
    # the house holds now is only told while the request is still to decide.
    def card(request)
      if (context = mail_send_files(request)) then mail_card(request, context)
      elsif request.capability.name == "cast.segment.submit" then cast_card(request)
      elsif !request.pending? then nil
      elsif (context = records(request)) then records_card(request, context)
      elsif (context = people(request)) then people_card(request, context)
      elsif (context = ward_threat(request)) then ward_threat_card(request, context)
      elsif (context = oidc(request)) then build_card(facts: context.to_a)
      end
    end

    # The bytes behind a card's file, for the ones a phone can show or play:
    # { bytes:, media_type: }, or nil.
    def media(request, index)
      case request.capability.name
      when "cast.segment.submit"
        bytes = index.zero? ? decode(request.arguments["audio_base64"]) : nil
        bytes && { bytes: bytes, media_type: AUDIO_TYPE }
      when "hob.mail.send_files"
        entry = index.negative? ? nil : attachments(request)[index]
        return nil unless entry.is_a?(Hash)

        if entry.key?("digest")
          blob = Blob.where(digest: entry["digest"].to_s).first
          bytes, type = blob&.bytes, blob&.media_type
        else
          bytes, type = decode(entry["content_base64"]), entry["mime_type"]
        end
        bytes && PHONE_IMAGE_TYPES.include?(type) ? { bytes: bytes, media_type: type } : nil
      end
    end

    def message(request)
      args = request.arguments
      { account: args["account"], to: Array(args["to"]), cc: Array(args["cc"]), subject: args["subject"], body: args["body"] }
    end

    def segment(request)
      args = request.arguments
      { cast: args["cast"], edition: args["edition"].presence || "today", headline: args["headline"], transcript: args["transcript"] }
    end

    def attachments(request)
      Array(request.arguments["attachments"])
    end

    # A reference (message_id, attachment_id: no bytes) or an upload
    # (filename, mime_type, content_base64), exactly as Email.file_entry!
    # tells them apart — but tolerant of whatever a still-pending request
    # holds, since nothing has validated it yet.
    def attachment(entry)
      entry = entry.is_a?(Hash) ? entry : {}
      return { kind: :ref, message_id: entry["message_id"], attachment_id: entry["attachment_id"] } if entry.key?("message_id") || entry.key?("attachment_id")

      entry.key?("digest") ? held(entry) : upload(entry)
    end

    # An image hob holds, shown from its own bytes as an upload would be;
    # one this person cannot see (or that is gone) says so instead.
    def held(entry)
      blob = Blob.where(digest: entry["digest"].to_s).first
      return { kind: :missing, digest: entry["digest"] } if blob.nil?

      { kind: :upload, filename: entry["filename"].presence || "(named from its digest)", mime_type: blob.media_type,
        size: blob.size, sha256: blob.digest.delete_prefix("sha256:"), preview: preview(blob.media_type, blob.bytes) }
    end

    def upload(entry)
      bytes = decode(entry["content_base64"])
      { kind: :upload, filename: entry["filename"], mime_type: entry["mime_type"], size: bytes&.bytesize,
        sha256: bytes && Digest::SHA256.hexdigest(bytes), preview: preview(entry["mime_type"], bytes) }
    end

    def decode(value)
      return nil unless value.is_a?(String) && value.present?

      Base64.strict_decode64(value)
    rescue ArgumentError
      nil
    end

    # -> { kind: :image, data_uri } | { kind: :pdf } | { kind: :text, excerpt } |
    #    { kind: :unsupported, note } | { kind: :undecodable }. Never the bytes
    #    themselves outside the data URI a real inline image needs.
    def preview(mime_type, bytes)
      return { kind: :undecodable } if bytes.nil?

      case mime_type
      when *IMAGE_TYPES
        { kind: :image, data_uri: "data:#{mime_type};base64,#{Base64.strict_encode64(bytes)}" }
      when "image/heic"
        { kind: :unsupported, note: "heic has no inline preview in this stack; showing file facts only" }
      when "application/pdf"
        { kind: :pdf }
      when "text/plain"
        { kind: :text, excerpt: excerpt(bytes) }
      else
        { kind: :unsupported, note: "no inline preview for this file type; showing file facts only" }
      end
    end

    def excerpt(bytes, limit = 500)
      text = bytes.dup.force_encoding(Encoding::UTF_8).scrub("�")
      text.length > limit ? "#{text[0, limit]}…" : text
    end

    # --- cards ----------------------------------------------------------------

    def build_card(facts:, blocks: [], files: [], warning: nil)
      { facts: facts.filter_map { |label, value| { label: label, value: value.to_s } if value.present? },
        blocks: blocks.filter_map { |label, text, code| { label: label, text: text.to_s, code: code == :code } if text.present? },
        files: files, warning: warning }.compact
    end

    def mail_card(request, context)
      files = context[:attachments].each_with_index.map { |entry, index| file_card(entry, index) }
      missing = context[:attachments].any? { |a| a[:kind] == :missing }
      build_card(facts: [ [ "From", context[:account].presence || "the sender's default account" ], [ "To", context[:to].join(", ") ],
                          [ "Cc", context[:cc].join(", ") ], [ "Subject", context[:subject] ] ],
                 blocks: [ [ "Message", context[:body] ] ], files: files,
                 warning: ("An attached image was not found at your clearance; the send will fail." if missing))
    end

    def file_card(entry, index)
      case entry[:kind]
      when :missing then { index: index, name: entry[:digest].to_s, preview: "none", note: "Not found at your clearance" }
      when :ref then { index: index, name: "Attachment #{entry[:attachment_id]}", preview: "none", note: "Already in household mail, on message #{entry[:message_id]}" }
      else
        kind = entry[:preview][:kind]
        drawn = kind != :undecodable && PHONE_IMAGE_TYPES.include?(entry[:mime_type])
        { index: index, name: entry[:filename].to_s, media_type: entry[:mime_type].to_s, size: entry[:size], sha256: entry[:sha256],
          preview: if drawn then "image" elsif kind == :text then "text" else "none" end, excerpt: entry[:preview][:excerpt],
          note: ("Could not decode: invalid base64" if kind == :undecodable) }.compact
      end
    end

    def cast_card(request)
      context = segment(request)
      bytes = decode(request.arguments["audio_base64"])
      files = bytes ? [ { index: 0, name: "Segment audio", media_type: AUDIO_TYPE, size: bytes.bytesize, preview: "audio" } ] : []
      build_card(facts: [ [ "Cast", context[:cast] ], [ "Edition", context[:edition] ], [ "Headline", context[:headline] ] ],
                 blocks: [ [ "Transcript", context[:transcript] ] ], files: files,
                 warning: ("The audio is not valid base64; it will be refused." if bytes.nil?))
    end

    def records_card(request, context)
      args = request.arguments
      collection = context[:collection]
      case context[:kind]
      when "create"
        build_card(facts: [ [ "New collection", args["name"] ], [ "Realm", args["realm"].presence || request.realm ], [ "Keyed by", args["key"] ],
                            [ "Holds", args["description"] ], [ "Schema", ("none: any object holding the key would do" if args["schema"].blank?) ] ],
                   blocks: [ [ "Schema", pretty(args["schema"]), :code ] ])
      when "missing"
        build_card(facts: [ [ "Collection", collection ] ], warning: "There is no live collection by that name; allowing this would fail.")
      when "update"
        changes = context[:schema_changes]
        refused = context[:refused]
        refused = "#{refused} of the current records (they stay as written)" if refused.is_a?(Integer)
        schema = if changes then "version #{collection.schema_version} → #{collection.schema_version + 1}" elsif args.key?("schema") then "unchanged" end
        build_card(facts: [ [ "Collection", "#{collection.name}, #{collection.records.live.count} records" ], [ "New description", args["description"] ],
                            [ "Description now", (collection.description if args.key?("description")) ],
                            [ "Schema", schema ], [ "Would refuse", refused ] ],
                   blocks: changes ? [ [ "Schema now", pretty(collection.schema) || "none", :code ], [ "Schema asked for", pretty(args["schema"]) || "none", :code ] ] : [])
      when "delete"
        record = context[:record]
        return build_card(facts: [ [ "Collection", collection.name ], [ "Key", args["key"] ] ], warning: "There is no live record with that key; allowing this would fail.") if record.nil?

        build_card(facts: [ [ "Would retract", "#{record.ref}, version #{record.version}" ], [ "Last written by", record.written_by.name ],
                            [ "Undo", "Restorable from Records until purged" ] ],
                   blocks: [ [ "The record", pretty(record.data), :code ] ])
      when "collection_delete"
        build_card(facts: [ [ "Would retract", "#{collection.name} and all #{context[:count]} records in it" ],
                            [ "Last written", context[:last]&.strftime("%b %-d %Y") || "never" ], [ "Holds", collection.description ],
                            [ "Undo", "Restorable from Records until purged; the name stays taken until then" ] ])
      end
    end

    def people_card(request, context)
      args = request.arguments
      facts = case request.capability.name
      when "people.merge"
        [ [ "Keep", describe(context[:into]) ], [ "Fold in", describe(context[:from]) ],
          [ "Then", "The second answers as the first: its handles, circles, and open loops move; its events and notes are read with the first's." ] ]
      when "people.handle.add"
        [ [ "Person", describe(context[:person]) ], [ "Add", args["handle"] ], [ "Already belongs to", context[:owner]&.display_name ] ]
      when "people.loop.dismiss"
        open = context[:loop]
        [ [ "Loop", open ? "#{open.kind.tr('_', ' ')} with #{describe(open.person)}, #{open.age_days}d: #{open.summary}" : "not found, or not open" ],
          [ "And", ("That handle never opens a loop again" if args["never_again"]) ] ]
      else []
      end
      build_card(facts: facts + [ [ "Why", args["reason"] ] ])
    end

    def describe(person)
      return "not found" if person.nil?

      "#{person.display_name} (#{person.realm}; #{person.handles.map(&:address).join(', ').presence || 'no handles'}; " \
        "#{person.groups.map(&:name).join(', ').presence || 'no circles'})"
    end

    def ward_threat_card(request, context)
      args = request.arguments
      threat = context[:threat]
      after = if request.capability.name == "ward.threat.accept_risk"
        "Accepted as a known risk; it re-surfaces every #{args['review_days'] || 30} days until patched or stood down."
      else
        "The watch ends now and the threat resolves as stood down."
      end
      return build_card(facts: [ [ "Threat", args["threat"] ], [ "Why", args["reason"] ] ], warning: "That threat was not found.") if threat.nil?

      affected = threat.affected.first(8).map { |a| [ a["name"], a["component"], a["version"], a["verdict"], a["exposure"] ].compact.join(" · ") }
      build_card(facts: [ [ "Threat", threat.title ], [ "Kind", threat.kind ], [ "Status", threat.status.tr("_", " ") ], [ "CVEs", threat.cve_ids.join(", ") ],
                          [ "Severity", [ threat.assessed_severity || "not assessed", threat.confidence ].compact.join(" · ") ],
                          [ "Affects", affected.join("\n") ],
                          [ "Window", ("until #{threat.expires_at.utc.iso8601}" if threat.actor? && threat.expires_at) ],
                          [ "Then", after ], [ "Why", args["reason"] ] ])
    end

    def pretty(value)
      value.present? ? JSON.pretty_generate(value) : nil
    end
  end
end
