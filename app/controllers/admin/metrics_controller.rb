module Admin
  # What the household counts (METRICS.md), for the people it belongs to:
  # every metric with how it stands, and one metric's periods and latest
  # points. Reading only: a metric is defined, reported to, and removed
  # through metrics.* or hob:metrics:*.
  class MetricsController < BaseController
    POINTS_SHOWN = 50

    def index
      retired, live = Metric.includes(:principal, :proposed_by).order(:name).partition(&:retired?)
      @metrics = live + retired
      @standing = @metrics.to_h { |metric| [ metric.id, Metrics.standing(metric) ] }
      @series = @metrics.to_h { |metric| [ metric.id, Metrics.read("metric" => metric.name)["series"] ] }
    end

    def show
      @metric = Metric.find_by!(name: params[:name])
      @standing = Metrics.standing(@metric)
      @read = Metrics.read("metric" => @metric.name)
      @points = @metric.points.includes(:written_by).order(at: :desc).limit(POINTS_SHOWN)
      @count = @metric.points.count
    end
  end
end
