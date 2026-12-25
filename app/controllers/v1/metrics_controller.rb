module V1
  # What the household counts (METRICS.md), for a person's own app: the
  # companion app reports Apple Health through here (clients/ios). A person's
  # key defines without confirmation, since the person is who would confirm.
  # Agents list, read and report through the sentinel.
  #
  # GET  /v1/metrics?whose=&retired=true   every metric in sight and how it stands, whose key this is,
  #                                        the realms it may count in, and the household's time zone
  # POST /v1/metrics { name, … }           define one, or change it (Metrics.define)
  # POST /v1/metrics/points { metric, points: [{ value, at, note?, source? }] }
  class MetricsController < ApplicationController
    # The body goes to Metrics as it came, and an unknown field is refused there.
    wrap_parameters false

    before_action :require_trusted!

    rescue_from(::Metrics::Invalid) { |e| render json: { error: e.message }, status: :unprocessable_entity }
    rescue_from(::Metrics::NotFound) { |e| render json: { error: e.message }, status: :not_found }

    def index
      filters = { "whose" => params[:whose].presence, "retired" => (true if params[:retired] == "true") }.compact
      render json: ::Metrics.list(filters).merge(
        principal: Current.principal.name, time_zone: ::Metrics.zone.tzinfo.name,
        realms: Realm.where(rank: ..clearance_rank).order(:rank).pluck(:slug)
      )
    end

    def create
      result = ::Metrics.define(request.request_parameters, owner: Current.principal)
      render json: result, status: result["created"] ? :created : :ok
    end

    # `points` only, never a bare `value`: the logs filter it by that name.
    def record
      given = request.request_parameters
      raise ::Metrics::Invalid, "points is required" unless given.key?("points")

      render json: ::Metrics.record(given, by: ::Metrics::Writer.new(principal: Current.principal, surface: Current.surface))
    end
  end
end
