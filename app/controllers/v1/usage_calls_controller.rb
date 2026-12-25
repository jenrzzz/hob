module V1
  # The whole household's ledger for a person's phone, as /admin/usage has
  # it. GET /v1/usage is the surfaces' own summary.
  #
  # GET /v1/usage/report?period=&group=&metric=&from=&to=&<filter>=   the chart, totals and breakdowns
  # GET /v1/usage/calls?…&before=                                      the calls behind them, a page at a time
  # GET /v1/usage/calls/:id                                            one call: its prompt, answer and tools
  class UsageCallsController < ApplicationController
    PER_PAGE = 50
    BREAKDOWNS = { operation: "Operation", role: "Role", model: "Model", surface: "Surface", principal_id: "Who" }.freeze

    before_action :require_trusted!

    def report
      report = usage_report
      totals = report.series_totals
      render json: {
        period: report.period, group: report.group, metric: report.metric, unit: report.unit, label: report.selection_label,
        periods: choices(UsageEvent::Report::PERIODS), groups: choices(UsageEvent::Report::GROUPS), statuses: choices(UsageEvent::Report::STATUSES),
        series: report.series.map { |s| { key: s.key, name: s.name, slot: s.slot, total: totals[s.key] } },
        buckets: report.buckets.map { |b| bucket_json(report, b) },
        stats: report.stats, breakdowns: breakdowns(report), unpriced_models: ModelPrice.unpriced_models
      }.compact
    end

    def calls
      rows, following = Keyset.page(usage_report.selection_scope.includes(:principal), before: params[:before], limit: PER_PAGE)
      render json: { calls: rows.map(&:row_json), next: following }.compact
    end

    def show
      render json: UsageEvent::Detail.new(UsageEvent.includes(:principal).find(params[:id]))
    end

    private

    def usage_report
      UsageEvent::Report.new(params.permit(:period, :group, :metric, :from, :to, *UsageEvent::Report::FILTER_DIMS))
    end

    def choices(options) = options.map { |key, label| { key: key, label: label } }

    # `from` and `to` go back as they came, to look at just this bar.
    def bucket_json(report, bucket)
      { from: bucket.starts_at.iso8601, to: bucket.ends_at.iso8601, label: report.bucket_label(bucket.starts_at),
        long_label: report.bucket_label(bucket.starts_at, long: true), calls: bucket.calls, values: bucket.values.select { |_, v| v.positive? } }
    end

    # Each row's `key` is what to filter `dim` by.
    def breakdowns(report)
      rows = { operation: report.by_operation, role: report.by_role, model: report.by_model, surface: report.by_surface, principal_id: report.by_principal }
      list = rows.map do |dim, found|
        { dim: dim, label: BREAKDOWNS.fetch(dim),
          rows: found.map { |r| r.except(:key, :name).merge(key: (r[:key] || UsageEvent::Report::NONE).to_s, name: r[:name] || r[:key] || "(none)").compact } }
      end
      list << { dim: :tool, label: "Tools the model called", rows: report.by_tool.map { |t| { key: t[:key], name: t[:key], calls: t[:calls] } } }
    end
  end
end
