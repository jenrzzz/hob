module Sentinel
  # The native venue: capabilities hob fulfils in-process. A handler declares
  # what it is (CAPABILITY) and does it (#call → a JSON-able Hash). Adding
  # one is a class here plus `Sentinel::Native.sync!` (seeds run it), which
  # upserts the Capability row policies refer to.
  module Native
    class Error < StandardError; end

    HANDLERS = {
      "complete" => "Sentinel::Native::Complete",
      "usage" => "Sentinel::Native::Usage",
      "conversations_list" => "Sentinel::Native::ConversationsList",
      "conversation_read" => "Sentinel::Native::ConversationRead",
      "conversation_event" => "Sentinel::Native::ConversationEvent",
      "mission_create" => "Sentinel::Native::MissionCreate",
      "schedule_create" => "Sentinel::Native::ScheduleCreate",
      "schedule_list" => "Sentinel::Native::ScheduleList",
      "schedule_cancel" => "Sentinel::Native::ScheduleCancel",
      "agent_message" => "Sentinel::Native::AgentMessage",
      "todo_list" => "Sentinel::Native::TodoList",
      "todo_get" => "Sentinel::Native::TodoGet",
      "todo_lists" => "Sentinel::Native::TodoLists",
      "todo_create" => "Sentinel::Native::TodoCreate",
      "todo_update" => "Sentinel::Native::TodoUpdate",
      "todo_complete" => "Sentinel::Native::TodoComplete",
      "todo_drop" => "Sentinel::Native::TodoDrop",
      "ward_status" => "Sentinel::Native::WardStatus",
      "ward_audit_run" => "Sentinel::Native::WardAuditRun",
      "ward_portcheck" => "Sentinel::Native::WardPortcheck",
      "ward_threat_report" => "Sentinel::Native::WardThreatReport",
      "ward_threats" => "Sentinel::Native::WardThreats",
      "ward_threat_note" => "Sentinel::Native::WardThreatNote",
      "ward_threat_accept_risk" => "Sentinel::Native::WardThreatAcceptRisk",
      "ward_threat_standdown" => "Sentinel::Native::WardThreatStanddown",
      "capability_search" => "Sentinel::Native::CapabilitySearch",
      "board_post" => "Sentinel::Native::BoardPost",
      "board_read" => "Sentinel::Native::BoardRead",
      "calendar_push" => "Sentinel::Native::CalendarPush",
      "calendar_calendars" => "Sentinel::Native::CalendarCalendars",
      "calendar_events" => "Sentinel::Native::CalendarEvents",
      "mail_mailboxes" => "Sentinel::Native::MailMailboxes",
      "mail_search" => "Sentinel::Native::MailSearch",
      "mail_message_get" => "Sentinel::Native::MailMessageGet",
      "mail_poll" => "Sentinel::Native::MailPoll",
      "mail_mailbox_create" => "Sentinel::Native::MailMailboxCreate",
      "mail_move" => "Sentinel::Native::MailMove",
      "mail_send" => "Sentinel::Native::MailSend",
      "mail_reply" => "Sentinel::Native::MailReply",
      "attachment_get" => "Sentinel::Native::AttachmentGet",
      "mail_download" => "Sentinel::Native::MailDownload",
      "mail_send_attachment" => "Sentinel::Native::MailSendAttachment",
      "mail_send_files" => "Sentinel::Native::MailSendFiles",
      "text_chats" => "Sentinel::Native::TextChats",
      "text_messages" => "Sentinel::Native::TextMessages",
      "text_poll" => "Sentinel::Native::TextPoll",
      "text_send" => "Sentinel::Native::TextSend",
      "note_folders" => "Sentinel::Native::NoteFolders",
      "note_search" => "Sentinel::Native::NoteSearch",
      "note_get" => "Sentinel::Native::NoteGet",
      "note_create" => "Sentinel::Native::NoteCreate",
      "note_append" => "Sentinel::Native::NoteAppend",
      "note_update" => "Sentinel::Native::NoteUpdate",
      "budget_accounts" => "Sentinel::Native::BudgetAccounts",
      "budget_categories" => "Sentinel::Native::BudgetCategories",
      "budget_transactions" => "Sentinel::Native::BudgetTransactions",
      "budget_transaction_get" => "Sentinel::Native::BudgetTransactionGet",
      "budget_transaction_create" => "Sentinel::Native::BudgetTransactionCreate",
      "budget_transaction_update" => "Sentinel::Native::BudgetTransactionUpdate",
      "browse_open" => "Sentinel::Native::BrowseOpen",
      "browse_act" => "Sentinel::Native::BrowseAct",
      "browse_snapshot" => "Sentinel::Native::BrowseSnapshot",
      "browse_close" => "Sentinel::Native::BrowseClose",
      "browse_sessions" => "Sentinel::Native::BrowseSessions",
      "http_get" => "Sentinel::Native::HttpGet",
      "http_post" => "Sentinel::Native::HttpPost",
      "records_collections" => "Sentinel::Native::RecordsCollections",
      "records_get" => "Sentinel::Native::RecordsGet",
      "records_query" => "Sentinel::Native::RecordsQuery",
      "records_history" => "Sentinel::Native::RecordsHistory",
      "records_changes" => "Sentinel::Native::RecordsChanges",
      "records_put" => "Sentinel::Native::RecordsPut",
      "records_put_many" => "Sentinel::Native::RecordsPutMany",
      "records_collection_create" => "Sentinel::Native::RecordsCollectionCreate",
      "records_collection_update" => "Sentinel::Native::RecordsCollectionUpdate",
      "records_delete" => "Sentinel::Native::RecordsDelete",
      "records_collection_delete" => "Sentinel::Native::RecordsCollectionDelete",
      "people_list" => "Sentinel::Native::PeopleList",
      "people_get" => "Sentinel::Native::PeopleGet",
      "people_loops" => "Sentinel::Native::PeopleLoops",
      "people_groups" => "Sentinel::Native::PeopleGroups",
      "people_create" => "Sentinel::Native::PeopleCreate",
      "people_update" => "Sentinel::Native::PeopleUpdate",
      "people_classify" => "Sentinel::Native::PeopleClassify",
      "people_record" => "Sentinel::Native::PeopleRecord",
      "people_note" => "Sentinel::Native::PeopleNote",
      "people_loop_snooze" => "Sentinel::Native::PeopleLoopSnooze",
      "people_handle_add" => "Sentinel::Native::PeopleHandleAdd",
      "people_merge" => "Sentinel::Native::PeopleMerge",
      "people_loop_dismiss" => "Sentinel::Native::PeopleLoopDismiss",
      "daybook_read" => "Sentinel::Native::DaybookRead",
      "situation_get" => "Sentinel::Native::SituationGet",
      "console_open" => "Sentinel::Native::ConsoleOpen",
      "console_act" => "Sentinel::Native::ConsoleAct",
      "console_screen" => "Sentinel::Native::ConsoleScreen",
      "console_close" => "Sentinel::Native::ConsoleClose",
      "console_sessions" => "Sentinel::Native::ConsoleSessions",
      "shell_hosts" => "Sentinel::Native::ShellHosts",
      "shell_exec" => "Sentinel::Native::ShellExec",
      "shell_read" => "Sentinel::Native::ShellRead",
      "shell_write" => "Sentinel::Native::ShellWrite",
      "shell_save_image" => "Sentinel::Native::ShellSaveImage",
      "shell_view_image" => "Sentinel::Native::ShellViewImage",
      "code_start" => "Sentinel::Native::CodeStart",
      "code_status" => "Sentinel::Native::CodeStatus",
      "irc_channels" => "Sentinel::Native::IrcChannels",
      "irc_join" => "Sentinel::Native::IrcJoin",
      "irc_part" => "Sentinel::Native::IrcPart",
      "irc_say" => "Sentinel::Native::IrcSay",
      "irc_read" => "Sentinel::Native::IrcRead",
      "irc_topic" => "Sentinel::Native::IrcTopic",
      "cast_segment_submit" => "Sentinel::Native::CastSegmentSubmit",
      "intentions_list" => "Sentinel::Native::IntentionsList",
      "intentions_set" => "Sentinel::Native::IntentionsSet",
      "intentions_verdict" => "Sentinel::Native::IntentionsVerdict",
      "display_list" => "Sentinel::Native::DisplayList",
      "display_show" => "Sentinel::Native::DisplayShow",
      "display_send" => "Sentinel::Native::DisplaySend",
      "display_clear" => "Sentinel::Native::DisplayClear",
      "display_preview" => "Sentinel::Native::DisplayPreview",
      "display_boards" => "Sentinel::Native::DisplayBoards",
      "display_board_put" => "Sentinel::Native::DisplayBoardPut",
      "display_board_delete" => "Sentinel::Native::DisplayBoardDelete",
      "display_rotation_add" => "Sentinel::Native::DisplayRotationAdd",
      "display_rotation_remove" => "Sentinel::Native::DisplayRotationRemove",
      "intentions_recipients" => "Sentinel::Native::IntentionsRecipients",
      "intentions_recipient_set" => "Sentinel::Native::IntentionsRecipientSet",
      "intentions_stake_dispute" => "Sentinel::Native::IntentionsStakeDispute",
      "intentions_stake_rule" => "Sentinel::Native::IntentionsStakeRule",
      "intentions_stake_begin" => "Sentinel::Native::IntentionsStakeBegin",
      "intentions_stake_fill" => "Sentinel::Native::IntentionsStakeFill",
      "intentions_stake_settle" => "Sentinel::Native::IntentionsStakeSettle",
      "metrics_list" => "Sentinel::Native::MetricsList",
      "metrics_read" => "Sentinel::Native::MetricsRead",
      "metrics_record" => "Sentinel::Native::MetricsRecord",
      "metrics_define" => "Sentinel::Native::MetricsDefine",
      "metrics_delete" => "Sentinel::Native::MetricsDelete",
      "oidc_clients" => "Sentinel::Native::OidcClientsList",
      "oidc_client_provision" => "Sentinel::Native::OidcClientProvision",
      "oidc_client_rotate" => "Sentinel::Native::OidcClientRotate",
      "oidc_groups" => "Sentinel::Native::OidcGroupsList",
      "oidc_group_create" => "Sentinel::Native::OidcGroupCreate",
      "oidc_group_change" => "Sentinel::Native::OidcGroupChange",
      "artifacts_publish" => "Sentinel::Native::ArtifactsPublish",
      "artifacts_upload" => "Sentinel::Native::ArtifactsUpload",
      "artifacts_list" => "Sentinel::Native::ArtifactsList",
      "artifacts_get" => "Sentinel::Native::ArtifactsGet",
      "artifacts_remarks" => "Sentinel::Native::ArtifactsRemarks",
      "artifacts_remark" => "Sentinel::Native::ArtifactsRemark"
    }.freeze

    # Images a handler hands back (KVM.md: a console's screen) ride under
    # this key, as [{ "data" => base64, "mimeType" }], and never reach a
    # request row: split_images takes them off before the result is stored,
    # and the MCP transport sends them on as `image` content blocks.
    IMAGES = "_images"

    module_function

    # -> [the result without its images, the images (empty when none)].
    def split_images(result)
      return [ result, [] ] unless result.is_a?(Hash) && result.key?(IMAGES)

      [ result.except(IMAGES), Array(result[IMAGES]) ]
    end

    def handler(name)
      HANDLERS[name.to_s]&.constantize
    end

    def handlers
      HANDLERS.transform_values(&:constantize)
    end

    # Whether a handler says where its requests land (its own `sink`), and
    # so whether a grant's release can apply to it.
    def lands?(handler)
      handler.respond_to?(:sink) && handler.method(:sink).owner != Base.singleton_class
    end

    # Upsert a Capability row per handler. Description, schema, whether only
    # a person may approve it (CAPABILITY["requires_person"]) and whether only
    # a rule naming agent and capability opens it ("requires_named_grant")
    # follow the code; realm, kind, and enabled are left alone once a row exists so a
    # household can tune them.
    def sync!
      handlers.map do |key, klass|
        spec = klass::CAPABILITY
        Capability.find_or_initialize_by(name: spec["name"]).tap do |cap|
          cap.venue = "native"
          cap.config = { "handler" => key, "requires_person" => spec["requires_person"] || nil,
                         "requires_named_grant" => spec["requires_named_grant"] || nil }.compact
          cap.description = spec["description"]
          cap.input_schema = spec["input_schema"]
          cap.kind = spec["kind"] if cap.new_record?
          cap.realm = spec["realm"] if cap.new_record?
          cap.save!
        end
      end
    end

    class Base
      attr_reader :request, :arguments

      def initialize(request)
        @request = request
        @arguments = request.arguments
      end

      # Where this request would become visible, when that is somewhere with
      # a realm of its own: a Sentinel::Release::Sink, or nil for a handler
      # that puts nothing anywhere. Asked by the gate before anything runs,
      # so it must only look. A handler that answers lets its agent's grant
      # release to that realm; one that does not can never go down.
      def self.sink(_request)
        nil
      end

      # The realm this request acts at: lower than where it was asked from
      # when it was released.
      def realm
        request.acting_realm
      end

      private

      def require_argument(name)
        value = arguments[name.to_s]
        raise Error, "#{name} is required" if value.blank?

        value
      end

      def node_json(node)
        { hash: node.content_hash, parent: node.parent_hash, role: node.role, speaker: node.speaker, kind: node.kind,
          content: node.content, meta: node.meta.except(Slip::TAG), created_at: node.created_at }
      end
    end
  end
end
