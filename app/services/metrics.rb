# Metrics (METRICS.md): what the household counts, and which way it wants
# each number to go. A metric says what is counted and how a period's
# points become one number; a point is one reading, with who reported it.
# This module is the only door.
#
#   Metrics.define({ "name" => "groceries", "title" => "Grocery spending", "unit" => "USD",
#                    "measure" => "...", "better" => "lower", "period" => "month", "target" => 900 }, owner: person)
#   Metrics.record({ "metric" => "groceries", "value" => 84.12, "at" => "2026-12-24" }, by: writer)
#   Metrics.read("metric" => "groceries", "by" => "month")
#
# Which metrics exist for a call is RLS's answer (both tables are
# realm-scoped): a metric above the caller's clearance is simply not found.
# `by:` is a Writer, taken from the request, never from the arguments.
#
# Periods are days, weeks from Monday, and months where the household is
# (HOB_TIME_ZONE), and are named by their first day. A period nobody
# reported in is absent, never zero: hob cannot tell nothing happening from
# nobody looking.
module Metrics
  class Error < StandardError; end
  class NotFound < Error; end   # no such metric (or not visible at this clearance)
  class Invalid < Error; end    # the caller's mistake

  Writer = Records::Writer

  DEFINE_ATTRIBUTES = %w[name title unit measure aggregate period better target tolerance realm retired].freeze
  CREATE_REQUIRED = %w[title unit measure better].freeze
  LIST_FILTERS = %w[whose retired].freeze
  RECORD_ATTRIBUTES = %w[metric value at note source points].freeze
  POINT_ATTRIBUTES = %w[value at note source].freeze
  READ_ATTRIBUTES = %w[metric by from to limit].freeze
  DELETE_ATTRIBUTES = %w[metric from to].freeze
  # What a read can be folded by: every point as reported, or a period.
  GRAINS = ([ "points" ] + Metric::PERIODS).freeze
  BATCH_LIMIT = 100
  # How many periods back a read goes when it is not told where to start.
  DEFAULT_PERIODS = 12
  DEFAULT_LIMIT = 200
  MAX_LIMIT = 1000
  FUTURE_SKEW = 5.minutes
  # The first day of a point's period (day, week, month) in a time zone:
  # `at` is stored as UTC without a zone.
  BUCKET_SQL = %{DATE_TRUNC(?, ("at" AT TIME ZONE 'UTC') AT TIME ZONE ?)::date}.freeze
  DATE = /\A\d{4}-\d{2}-\d{2}\z/
  NUMBER = /\A-?\d+(\.\d+)?\z/

  module_function

  def zone
    Intentions.zone
  end

  def today(now = Time.current)
    now.in_time_zone(zone).to_date
  end

  # ---- reading --------------------------------------------------------------

  # Every metric in sight and how it stands: the latest point, the period in
  # progress, the two before it, and whether the last full one beat the one
  # before. -> { today, metrics: [{ ..., latest, this, last, before, trend }] }
  def list(filters = {})
    filters = known!(filters, LIST_FILTERS, "filter")
    scope = Metric.includes(:principal, :proposed_by).order(:name)
    scope = scope.live unless filters["retired"] == true
    scope = scope.where(principal: principal!(filters["whose"])) if filters["whose"].present?
    { "today" => today.iso8601, "metrics" => scope.map { |metric| metric.as_json.merge(standing(metric)) } }
  end

  # One metric's numbers over a stretch of time, a period at a time or point
  # by point, oldest first. -> { metric, by, from, to, series, summary, truncated }
  def read(attrs)
    attrs = known!(attrs, READ_ATTRIBUTES, "attribute")
    metric = find!(attrs["metric"])
    grain = attrs["by"].presence || metric.period
    raise Invalid, "by is one of #{GRAINS.join(', ')}" unless GRAINS.include?(grain)

    limit = attrs.key?("limit") ? limit!(attrs["limit"]) : DEFAULT_LIMIT
    from = attrs["from"].present? ? time!(attrs["from"], "from") : default_from(metric, grain)
    to = attrs["to"].present? ? time!(attrs["to"], "to", closing: true) : nil
    raise Invalid, "from must be before to" if to && from >= to

    series, values, truncated = grain == "points" ? points_between(metric, from, to, limit) : periods_between(metric, grain, from, to, limit)
    { "metric" => metric.as_json, "by" => grain, "from" => from.utc.iso8601, "to" => to&.utc&.iso8601,
      "series" => series, "summary" => summary(metric, values), "truncated" => truncated }.compact
  end

  # ---- writing --------------------------------------------------------------

  # Report one value, or up to BATCH_LIMIT `points`, all or nothing. A point
  # is found by its instant: the same instant with the same value is nothing,
  # and with another corrects it. -> { metric, points, changed, unchanged, this, last, trend }
  def record(attrs, by:)
    attrs = known!(attrs, RECORD_ATTRIBUTES, "attribute")
    metric = find!(attrs["metric"])
    raise Invalid, "#{metric.name} is retired: nothing more is counted for it" if metric.retired?

    now = Time.current.floor(6)
    given = points_given(attrs).map.with_index { |point, i| point!(point, now, attrs.key?("points") ? "points[#{i}]" : nil) }
    twice = given.map { |point| point["at"] }.tally.find { |_at, count| count > 1 }
    raise Invalid, "two points share #{twice.first.utc.iso8601}: each point needs its own `at`" if twice

    changed = 0
    written = MetricPoint.transaction do
      given.map do |attributes|
        point = metric.points.find_or_initialize_by(at: attributes["at"])
        point.assign_attributes(attributes.except("at"))
        next point unless point.new_record? || point.changed?

        point.assign_attributes(written_by: by.principal, surface: by.surface, sentinel_request_id: by.request_id, realm: metric.realm)
        invalid!(point) unless point.save
        changed += 1
        point
      end
    end
    metric.touch if changed.positive?
    { "metric" => metric.name, "unit" => metric.unit, "points" => written.map(&:as_json), "changed" => changed,
      "unchanged" => written.size - changed }.merge(standing(metric).slice("this", "last", "trend"))
  rescue ActiveRecord::RecordNotUnique
    raise Invalid, "another report for the same instant landed first; read the metric and report again"
  end

  # Make a metric, or change one by its name. `owner` is the person who said
  # yes (or did it themselves); `proposed_by` the agent that asked, when one
  # did. -> { metric, created, changed: [what was changed] }
  def define(attrs, owner:, proposed_by: nil, request_id: nil)
    attrs = known!(attrs, DEFINE_ATTRIBUTES, "attribute")
    raise Invalid, "a metric is a person's to define; there is none to say so here" unless owner&.trusted?

    name = attrs["name"].to_s.strip
    raise Invalid, "name is required" if name.blank?

    metric = Metric.find_by(name: name)
    if metric
      raise Invalid, "realm cannot be changed once a metric exists" if attrs["realm"].present? && attrs["realm"] != metric.realm
    else
      missing = CREATE_REQUIRED.select { |key| attrs[key].blank? }
      raise Invalid, "a new metric needs #{missing.to_sentence}" if missing.any?

      realm = attrs["realm"].presence || Current.clearance or raise Invalid, "realm is required"
      realm!(realm)
      metric = Metric.new(name: name, realm: realm, principal: owner, proposed_by: proposed_by, sentinel_request_id: request_id)
    end

    created = metric.new_record?
    apply(metric, attrs)
    changed = created ? [] : metric.changed.map { |field| field == "retired_at" ? "retired" : field }
    invalid!(metric) unless metric.save
    { "metric" => metric.as_json, "created" => created, "changed" => changed }
  rescue ActiveRecord::RecordNotUnique
    raise Invalid, "a metric named #{name.inspect} already exists"
  end

  # Remove a metric and every point of it, or with `from` or `to` only the
  # points in that stretch. Gone for good. -> { metric, points, removed }
  def delete(attrs)
    attrs = known!(attrs, DELETE_ATTRIBUTES, "attribute")
    metric = find!(attrs["metric"])
    unless attrs.key?("from") || attrs.key?("to")
      count = metric.points.count
      metric.destroy!
      return { "metric" => metric.name, "points" => count, "removed" => true }
    end

    from = attrs.key?("from") ? time!(attrs["from"], "from") : nil
    to = attrs.key?("to") ? time!(attrs["to"], "to", closing: true) : nil
    raise Invalid, "from must be before to" if from && to && from >= to

    scope = metric.points
    scope = scope.where(at: from..) if from
    scope = scope.where(at: ...to) if to
    { "metric" => metric.name, "points" => scope.delete_all, "removed" => false }
  end

  # The metric called (or with the id) `ref`, or NotFound.
  def find!(ref)
    raise Invalid, "metric is required: its name" if ref.blank?
    raise Invalid, "metric must be a name" unless ref.is_a?(String)

    Metric.find_by(name: ref) || Metric.find_by(id: ref) or raise NotFound, "no metric named #{ref.inspect}"
  end

  # ---- periods --------------------------------------------------------------

  # The first day of the period `date` falls in.
  def period_start(date, period)
    case period
    when "day" then date
    when "week" then date.beginning_of_week(:monday)
    else date.beginning_of_month
    end
  end

  # The first day of the period `count` periods on from the one starting `date`.
  def step(date, period, count = 1)
    case period
    when "day" then date + count
    when "week" then date + (7 * count)
    else date.advance(months: count)
    end
  end

  # Midnight on `date` where the household is.
  def local(date)
    zone.local(date.year, date.month, date.day)
  end

  # How a metric stands today, in its own period: -> { latest, this, last,
  # before, trend }, each absent when nothing was reported for it. `trend`
  # is the last full period against the one before it.
  def standing(metric, now = Time.current)
    this = period_start(today(now), metric.period)
    last = step(this, metric.period, -1)
    before = step(last, metric.period, -1)
    found = folded(metric, metric.period, local(before), nil).index_by(&:first)
    latest = metric.points.order(at: :desc).first
    {
      "latest" => latest && { "at" => latest.at.utc.iso8601, "value" => latest.value.to_f },
      "this" => found[this] && period_json(metric, metric.period, found[this], this),
      "last" => found[last] && period_json(metric, metric.period, found[last], this),
      "before" => found[before] && period_json(metric, metric.period, found[before], this),
      "trend" => metric.trend(found[last]&.second, found[before]&.second)
    }.compact
  end

  # -- private ---------------------------------------------------------------

  # [[first day, the period's number, how many points]], oldest first, for
  # the points in [from, to).
  def folded(metric, grain, from, to)
    raise Invalid, "by is one of #{GRAINS.join(', ')}" unless Metric::PERIODS.include?(grain)

    bucket = Arel.sql(MetricPoint.sanitize_sql_array([ BUCKET_SQL, grain, zone.tzinfo.name ]))
    number = Arel.sql(Metric::AGGREGATE_SQL.fetch(metric.aggregate))
    scope = metric.points.where(at: from..)
    scope = scope.where(at: ...to) if to
    scope.group(bucket).order(bucket).pluck(bucket, number, Arel.sql("COUNT(*)")).map { |day, value, count| [ day, value.to_d, count ] }
  end

  def period_json(metric, grain, (from, value, count), this)
    { "from" => from.iso8601, "to" => (step(from, grain) - 1).iso8601, "value" => shown(value), "points" => count,
      "on_target" => (metric.on_target?(value) if grain == metric.period), "partial" => (true if from == this) }.compact
  end

  def periods_between(metric, grain, from, to, limit)
    rows = folded(metric, grain, from, to)
    this = period_start(today, grain)
    [ rows.last(limit).map { |row| period_json(metric, grain, row, this) }, rows.last(limit).map(&:second), rows.size > limit ]
  end

  def points_between(metric, from, to, limit)
    scope = metric.points.includes(:written_by).where(at: from..)
    scope = scope.where(at: ...to) if to
    rows = scope.order(at: :desc).limit(limit + 1).to_a
    kept = rows.first(limit).reverse
    [ kept.map(&:as_json), kept.map(&:value), rows.size > limit ]
  end

  # What a series comes to. `trend` is its latest number against its first.
  def summary(metric, values)
    return { "count" => 0 } if values.empty?

    { "count" => values.size, "min" => shown(values.min), "max" => shown(values.max), "mean" => shown(values.sum / values.size),
      "first" => shown(values.first), "latest" => shown(values.last), "change" => shown(values.last - values.first),
      "trend" => (metric.trend(values.last, values.first) if values.size > 1) }.compact
  end

  def default_from(metric, grain)
    period = grain == "points" ? metric.period : grain
    local(step(period_start(today, period), period, 1 - DEFAULT_PERIODS))
  end

  def points_given(attrs)
    return [ attrs.slice(*POINT_ATTRIBUTES) ] unless attrs.key?("points")

    alone = attrs.keys & POINT_ATTRIBUTES
    raise Invalid, "give `points`, or one `value`: not both (#{alone.join(', ')})" if alone.any?

    points = attrs["points"]
    raise Invalid, "points is a list of 1 to #{BATCH_LIMIT}" unless points.is_a?(Array) && points.size.between?(1, BATCH_LIMIT)

    points
  end

  # One point as given -> the attributes to write, or Invalid naming it.
  def point!(point, now, label)
    prefix = label ? "#{label}: " : ""
    raise Invalid, "#{prefix}a point is an object: { value, at, note, source }" unless point.is_a?(Hash)

    point = point.to_h.stringify_keys
    unknown = point.keys - POINT_ATTRIBUTES
    raise Invalid, "#{prefix}unknown attribute #{unknown.join(', ')} (known: #{POINT_ATTRIBUTES.join(', ')})" if unknown.any?
    raise Invalid, "#{prefix}value is required: a number" if point["value"].nil?

    at = point["at"].present? ? time!(point["at"], "#{prefix}at") : now
    raise Invalid, "#{prefix}at is in the future (#{at.utc.iso8601}): a point is something that happened" if at > now + FUTURE_SKEW

    %w[note source].each do |field|
      raise Invalid, "#{prefix}#{field} must be text" unless point[field].nil? || point[field].is_a?(String)
    end
    { "at" => at.floor(6), "value" => number!(point["value"], "#{prefix}value") }
      .merge(point.slice("note", "source").transform_values { |text| text.to_s.strip.presence })
  end

  def apply(metric, attrs)
    %w[title unit measure].each { |field| metric[field] = attrs[field].to_s.strip if attrs.key?(field) }
    %w[aggregate period better].each { |field| metric[field] = attrs[field] if attrs.key?(field) }
    metric.target = attrs["target"].nil? ? nil : number!(attrs["target"], "target") if attrs.key?("target")
    metric.tolerance = attrs["tolerance"].nil? ? 0 : number!(attrs["tolerance"], "tolerance") if attrs.key?("tolerance")
    return unless attrs.key?("retired")
    raise Invalid, "retired is true or false" unless [ true, false ].include?(attrs["retired"])

    metric.retired_at = attrs["retired"] ? (metric.retired_at || Time.current) : nil
  end

  def principal!(name)
    Principal.find_by(name: name.to_s.strip.downcase) or raise NotFound, "no principal #{name}"
  end

  # A number as a reader wants it: a float, without an average's long tail.
  def shown(value)
    value.round(6).to_f
  end

  def number!(value, label)
    ok = case value
    when Integer, BigDecimal then true
    when Float then value.finite?
    when String then value.match?(NUMBER)
    else false
    end
    raise Invalid, "#{label} is a number, got #{value.inspect}" unless ok

    value.to_s.to_d
  end

  def limit!(value)
    raise Invalid, "limit is a whole number from 1 to #{MAX_LIMIT}" unless value.is_a?(Integer) && value.between?(1, MAX_LIMIT)

    value
  end

  # A date is the whole day where the household is: its midnight, or when
  # `closing` the midnight after, so a stretch `to` a date includes it.
  def time!(value, label, closing: false)
    raise Invalid, "#{label} is a date (YYYY-MM-DD) or an ISO 8601 time" unless value.is_a?(String)

    return local(Date.iso8601(value) + (closing ? 1 : 0)) if value.match?(DATE)

    Time.iso8601(value)
  rescue ArgumentError
    raise Invalid, "#{label} is a date (YYYY-MM-DD) or an ISO 8601 time, got #{value.inspect}"
  end

  def realm!(realm)
    Realm.rank_of(realm)
    if Current.clearance.present? && Realm.rank_of(realm) > Realm.rank_of(Current.clearance)
      raise Invalid, "realm #{realm} is above this request's clearance (#{Current.clearance})"
    end
  rescue ArgumentError => e
    raise Invalid, e.message
  end

  def known!(attrs, allowed, what)
    raise Invalid, "arguments must be an object" unless attrs.nil? || attrs.is_a?(Hash)

    attrs = (attrs || {}).to_h.stringify_keys
    unknown = attrs.keys - allowed
    raise Invalid, "unknown #{what}#{'s' if unknown.size > 1}: #{unknown.join(', ')} (known: #{allowed.join(', ')})" if unknown.any?

    attrs
  end

  def invalid!(row)
    raise Invalid, row.errors.full_messages.join("; ")
  end
end
