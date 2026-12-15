# Something a person said they would do, or stop doing, each week
# (INTENTIONS.md): a number, a line it must stay under or reach, what a
# broken week costs, and who is watching. Written only by Intentions.
#
# Weeks run Monday to Sunday where the household is, and are named by their
# Monday. The terms change only at a week's edge, as `amendments`: each says
# which terms and the Monday they are in force from, so a week is always
# judged by the terms it was lived under. Making the terms harder is in
# force from the week in progress. Making them easier (a looser line, a
# smaller stake, a witness gone, a different measure) waits at least seven
# days, so the person about to break one cannot let themselves off the
# night before.
class Intention < ApplicationRecord
  NAME = /\A[a-z0-9][a-z0-9._-]{0,63}\z/
  DIRECTIONS = %w[at_most at_least].freeze
  # What a week is judged by, and so what an amendment may hold.
  TERMS = %w[direction threshold unit measure stake currency witnesses forfeit_to arbiter].freeze

  belongs_to :principal
  belongs_to :created_by, class_name: "Principal", optional: true
  has_many :verdicts, class_name: "IntentionVerdict", dependent: :destroy

  validates :name, format: { with: NAME, message: "is lowercase letters, digits, '.', '_' and '-'" },
                   uniqueness: { scope: :principal_id }
  validates :title, :unit, :measure, :realm, :starts_on, presence: true
  validates :title, length: { maximum: 200 }
  validates :measure, length: { maximum: 2000 }
  validates :direction, inclusion: { in: DIRECTIONS }
  validates :threshold, numericality: { greater_than_or_equal_to: 0 }
  validates :stake, numericality: { greater_than_or_equal_to: 0 }
  validates :currency, format: { with: /\A[A-Z]{3,5}\z/, message: "is a code like USD or USDC" }
  validate :weeks_are_mondays

  before_create { self.id ||= ULID.generate }

  # The terms the week starting on `week` is judged by.
  def terms_for(week)
    terms = attributes.slice(*TERMS)
    amendments.each { |a| terms.merge!(a["terms"]) if Date.iso8601(a["from"]) <= week }
    terms.merge("threshold" => terms["threshold"].to_d, "stake" => terms["stake"].to_d)
  end

  # Whether the week starting on `week` is one this is judged for.
  def judged?(week)
    week >= starts_on && (ends_on.nil? || week < ends_on)
  end

  # Amendments not yet in force in the week starting on `week`.
  def pending(week)
    amendments.select { |a| Date.iso8601(a["from"]) > week }
  end

  # Fold into the row every amendment older than the last week that can
  # still be judged (the one before `this_week`).
  def settle!(this_week)
    last_week = this_week - 7
    settled, kept = amendments.partition { |a| Date.iso8601(a["from"]) <= last_week }
    return self if settled.empty?

    update!(terms_for(last_week).merge("amendments" => kept))
    self
  end

  def as_json_for_hob(this_week)
    terms = terms_for(this_week)
    {
      "id" => id, "name" => name, "whose" => principal.name, "title" => title,
      "direction" => terms["direction"], "threshold" => terms["threshold"].to_f, "unit" => terms["unit"],
      "measure" => terms["measure"], "stake" => terms["stake"].to_f, "currency" => terms["currency"],
      "reward" => reward.presence, "witnesses" => terms["witnesses"],
      "forfeit_to" => terms["forfeit_to"].presence, "arbiter" => terms["arbiter"].presence,
      "starts_on" => starts_on.iso8601, "ends_on" => ends_on&.iso8601,
      "judged_this_week" => judged?(this_week),
      "pending" => pending(this_week).map { |a| shown(a["terms"]).merge("in_force_from" => a["from"]) }.presence,
      "realm" => realm
    }.compact
  end

  private

  # An amendment's terms as a reader wants them: numbers as numbers.
  def shown(terms)
    terms.to_h { |term, value| [ term, %w[threshold stake].include?(term) ? value.to_d.to_f : value ] }
  end

  def weeks_are_mondays
    { starts_on: starts_on, ends_on: ends_on }.each do |field, date|
      errors.add(field, "is a Monday") if date && !date.monday?
    end
    errors.add(:amendments, "start on Mondays") unless amendments.all? { |a| Date.iso8601(a["from"]).monday? }
  end
end
