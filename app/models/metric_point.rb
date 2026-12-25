# One reading of a Metric (METRICS.md): the value, when it was true, and who
# reported it from where. Written only by Metrics.record. There is one point
# per metric per instant: reporting the same instant again with another
# value corrects the point, and with the same value is nothing. `realm` is
# the metric's, copied so RLS needs no join.
class MetricPoint < ApplicationRecord
  NOTE_LIMIT = 500
  SOURCE_LIMIT = 2000

  belongs_to :metric
  belongs_to :written_by, class_name: "Principal"

  validates :at, :realm, presence: true
  validates :value, numericality: true
  validates :note, length: { maximum: NOTE_LIMIT }
  validates :source, length: { maximum: SOURCE_LIMIT }

  before_create { self.id ||= ULID.generate }

  def as_json(*)
    { "at" => at.utc.iso8601, "value" => value.to_f, "note" => note, "source" => source,
      "written_by" => { "principal" => written_by.name, "surface" => surface }.compact }.compact
  end
end
