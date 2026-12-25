# Something the household counts and wants to go one way (METRICS.md): what
# the grocery run cost, the kilowatt-hours the house drew, how long someone
# slept. Written only by Metrics.
#
# A metric is judged a period at a time. `period` is the grain (a day, a
# week from Monday, a month) and `aggregate` is how that period's points
# become its one number: summed (money spent, energy used), averaged (a
# weight, a temperature), or the last, least or greatest of them. `better`
# says which way the number should go, and `target`, when there is one, is
# the line a period is held to.
#
# name and realm never change once a metric exists: the name is how every
# reporter finds it, and moving a realm is declassification.
class Metric < ApplicationRecord
  NAME = Intention::NAME
  AGGREGATES = %w[sum mean last min max].freeze
  PERIODS = %w[day week month].freeze
  BETTER = %w[lower higher near].freeze
  # Postgres for each aggregate, over a group of metric_points.
  AGGREGATE_SQL = {
    "sum" => "SUM(value)", "mean" => "AVG(value)", "min" => "MIN(value)", "max" => "MAX(value)",
    "last" => '(ARRAY_AGG(value ORDER BY "at" DESC))[1]'
  }.freeze

  belongs_to :principal
  belongs_to :proposed_by, class_name: "Principal", optional: true
  has_many :points, class_name: "MetricPoint", dependent: :delete_all

  validates :name, format: { with: NAME, message: "is lowercase letters, digits, '.', '_' and '-'" }, uniqueness: true
  validates :title, :unit, :measure, :realm, presence: true
  validates :title, length: { maximum: 200 }
  validates :unit, length: { maximum: 40 }
  validates :measure, length: { maximum: 2000 }
  validates :aggregate, inclusion: { in: AGGREGATES, message: "is one of #{AGGREGATES.join(', ')}" }
  validates :period, inclusion: { in: PERIODS, message: "is one of #{PERIODS.join(', ')}" }
  validates :better, inclusion: { in: BETTER, message: "is one of #{BETTER.join(', ')}" }
  validates :tolerance, numericality: { greater_than_or_equal_to: 0 }
  validate :near_has_a_target
  validate :owned_by_a_person
  validate :fixed_once_made, on: :update

  before_create { self.id ||= ULID.generate }

  scope :live, -> { where(retired_at: nil) }

  def retired?
    retired_at.present?
  end

  # Whether a period's number meets the target; nil when there is no target
  # or no number.
  def on_target?(value)
    return nil if target.nil? || value.nil?

    case better
    when "lower" then value <= target
    when "higher" then value >= target
    else (value - target).abs <= tolerance
    end
  end

  # How `now` stands against `before`: "better", "worse", or "flat"; nil
  # when either is missing. Near a target, closer is better.
  def trend(now, before)
    return nil if now.nil? || before.nil?

    gain = case better
    when "lower" then before - now
    when "higher" then now - before
    else (before - target).abs - (now - target).abs
    end
    gain.zero? ? "flat" : (gain.positive? ? "better" : "worse")
  end

  def as_json(*)
    { "id" => id, "name" => name, "title" => title, "unit" => unit, "measure" => measure,
      "aggregate" => aggregate, "period" => period, "better" => better, "target" => target&.to_f,
      "tolerance" => (tolerance.to_f if better == "near"), "whose" => principal.name,
      "proposed_by" => proposed_by&.name, "retired_at" => retired_at&.utc&.iso8601, "realm" => realm,
      "created_at" => created_at&.utc&.iso8601, "updated_at" => updated_at&.utc&.iso8601 }.compact
  end

  private

  def near_has_a_target
    errors.add(:target, "is required when better is near: near what?") if better == "near" && target.nil?
  end

  def owned_by_a_person
    errors.add(:principal, "must be a person") if principal && !principal.trusted?
  end

  def fixed_once_made
    %w[name realm].each { |field| errors.add(field, "cannot be changed once a metric exists") if will_save_change_to_attribute?(field) }
  end
end
