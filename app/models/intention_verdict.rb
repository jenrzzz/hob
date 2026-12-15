# How one week of an intention went (INTENTIONS.md): the number the judge
# found, the terms it was held to, and what came of it. One per intention
# per week, written by Intentions.verdict and never changed after.
#
# `stake_state` says what became of the money a broken week costs: `none`
# when nothing was owed, `logged` while hob only writes it down (there is no
# rail to pay it by yet), and `paid` or `burned` once there is.
class IntentionVerdict < ApplicationRecord
  OUTCOMES = %w[kept broken unmeasured].freeze
  STAKE_STATES = %w[none logged paid burned].freeze

  belongs_to :intention
  belongs_to :judged_by, class_name: "Principal"

  validates :week, :realm, :evidence, presence: true
  validates :week, uniqueness: { scope: :intention_id }
  validates :outcome, inclusion: { in: OUTCOMES }
  validates :stake_state, inclusion: { in: STAKE_STATES }
  validates :evidence, length: { maximum: 4000 }

  before_create { self.id ||= ULID.generate }

  def as_json(*)
    { "id" => id, "intention" => intention.name, "week" => week.iso8601, "week_ends" => (week + 6).iso8601,
      "value" => value&.to_f, "outcome" => outcome,
      "threshold" => terms["threshold"].to_f, "direction" => terms["direction"], "unit" => terms["unit"],
      "stake_owed" => stake_owed.to_f, "currency" => terms["currency"], "stake_state" => stake_state,
      "evidence" => evidence, "judged_by" => judged_by.name, "judged_at" => created_at.utc.iso8601, "realm" => realm }.compact
  end
end
