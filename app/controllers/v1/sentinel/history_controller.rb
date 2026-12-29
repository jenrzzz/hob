module V1
  module Sentinel
    # Everything ever asked, requests and petitions as one list, newest
    # first, a page at a time. People only.
    #
    # GET /v1/sentinel/history?agent=&capability=&status=&kind=requests|petitions|releases&before=
    #   → { items: [{ kind, id, agent, capability, about, status, decided_by, created_at, release?: { from, to, verdict, recalled_at? } }], next,
    #       agents, capabilities, statuses }
    #   `next` is the cursor to pass as `before`, absent on the last page.
    class HistoryController < ApplicationController
      before_action :require_trusted!

      def index
        page = ::Sentinel::History.new(params.permit(*::Sentinel::History::FILTERS).to_h.compact_blank.symbolize_keys, before: params[:before])
        render json: { items: page.rows.map { |row| serialize(row) }, next: page.next_cursor, agents: ::Sentinel::History.agents,
                       capabilities: ::Sentinel::History.capabilities, statuses: ::Sentinel::History.statuses }.compact
      end

      private

      # A row to list, not to decide from: arguments can hold whole files.
      def serialize(row)
        petition = row.is_a?(Petition)
        { kind: petition ? "petition" : "request", id: row.id, agent: row.principal.name,
          capability: petition ? row.capability_name : row.capability.name, about: (petition ? row.want : row.reason)&.truncate(300),
          status: row.status, decided_by: row.decider&.name || row.decided_by, created_at: row.created_at,
          release: (!petition && row.released? ? row.release.slice("from", "to", "verdict", "recalled_at") : nil) }.compact
      end
    end
  end
end
