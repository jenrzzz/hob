module Admin
  # Every gateway call the household made: what it cost, what failed, what
  # the model refused, and, for any one call, the prompt it saw, what it said
  # back, and the tools it asked for with their results. The ledger
  # (usage_events) is visible whatever the person's clearance; what a call
  # *said* (its payload, snapshot and conversation) is filtered by realm.
  class UsageController < BaseController
    PER_PAGE = 50

    def index
      @report = UsageEvent::Report.new(params.permit(:period, :group, :metric, :from, :to,
                                                     *UsageEvent::Report::FILTER_DIMS))
      @page = [ params[:page].to_i, 1 ].max
      rows = @report.calls.offset((@page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
      @more = rows.size > PER_PAGE
      @events = rows.first(PER_PAGE)
      @total = @report.stats[:calls]
      @options = { operation: distinct(:operation), model: distinct(:model), role: distinct(:role),
                   surface: distinct(:surface) }
      @unpriced_models = ModelPrice.unpriced_models
    end

    def show
      @event = UsageEvent.includes(:principal).find(params[:id])
      @detail = UsageEvent::Detail.new(@event)
      @payload = @detail.payload
      @snapshot = @detail.snapshot
      @conversation = @detail.conversation
      @tool_results = @detail.tool_results
      @attempts = @detail.attempts
      @related = @detail.related
    end

    private

    def distinct(column)
      UsageEvent.where(created_at: 90.days.ago..).where.not(column => [ nil, "" ]).distinct.order(column).pluck(column)
    end
  end
end
