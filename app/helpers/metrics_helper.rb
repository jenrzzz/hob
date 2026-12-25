# How the admin pages show a metric (METRICS.md): its numbers with their
# unit, its target as a line to read, and a series as a small chart.
module MetricsHelper
  # "210.5 USD"; a dash when there is no number.
  def metric_number(value, unit = nil)
    return "—" if value.nil?

    rounded = value.to_d.round(2)
    text = number_with_delimiter(rounded.frac.zero? ? rounded.to_i : rounded.to_f)
    unit ? "#{text} #{unit}" : text
  end

  # The line a period is held to: "≤ 200", "≥ 8,000", "69 ± 1.5".
  def metric_target(metric)
    return "—" if metric.target.nil?

    case metric.better
    when "lower" then "≤ #{metric_number(metric.target)}"
    when "higher" then "≥ #{metric_number(metric.target)}"
    else "#{metric_number(metric.target)} ± #{metric_number(metric.tolerance)}"
    end
  end

  # "summed by the week", "averaged by the day".
  def metric_folding(metric)
    how = { "sum" => "summed", "mean" => "averaged", "last" => "the last", "min" => "the least", "max" => "the greatest" }
    "#{how.fetch(metric.aggregate)} by the #{metric.period}"
  end

  # A series as an SVG line, oldest first, with the target as a dashed rule.
  # `periods` are Metrics.read's: { "from", "value" }.
  def metric_chart(metric, periods, width: 132, height: 30)
    return tag.span("—", class: "muted") if periods.empty?

    values = periods.map { |period| period["value"] }
    low, high = ([ *values, metric.target&.to_f ].compact).minmax
    span = high - low
    pad = 3.0
    x = ->(index) { values.one? ? width / 2.0 : pad + (index * (width - (2 * pad)) / (values.size - 1)) }
    y = ->(value) { span.zero? ? height / 2.0 : pad + ((high - value) * (height - (2 * pad)) / span) }
    label = "#{metric.title}: #{periods.first['from']} to #{periods.last['from']}, #{metric_number(values.first)} to #{metric_number(values.last, metric.unit)}"

    tag.svg(viewBox: "0 0 #{width} #{height}", width: width, height: height, role: "img", "aria-label": label, class: "metric-chart") do
      safe_join([
        tag.title(label),
        (tag.line(x1: 0, x2: width, y1: y.(metric.target.to_f).round(1), y2: y.(metric.target.to_f).round(1), class: "target") if metric.target),
        tag.polyline(points: values.each_with_index.map { |value, index| "#{x.(index).round(1)},#{y.(value).round(1)}" }.join(" ")),
        tag.circle(cx: x.(values.size - 1).round(1), cy: y.(values.last).round(1), r: 2.5)
      ].compact)
    end
  end
end
