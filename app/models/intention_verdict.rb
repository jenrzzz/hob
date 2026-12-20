# How one week of an intention went (INTENTIONS.md): the number the judge
# found, the terms it was held to, and what came of it. One per intention
# per week, written by Intentions.verdict and never changed after.
#
# `stake_state` says what became of the money a broken week costs
# (Intentions::Stakes): `none` when nothing was owed; `logged` when it was
# only written down (the intention names nowhere to pay it, or hob is not
# armed to pay); `owed` from the verdict until it is settled, payable once
# `stake_due_at` passes; then `paid`, `waived` by the arbiter, or, when no
# form would take it, `burning` and `burned` (Intentions::Burn) or
# `defaulted` when it could not be burned either. The judgment never changes; the
# stake's fields are the only ones written after.
class IntentionVerdict < ApplicationRecord
  OUTCOMES = %w[kept broken unmeasured].freeze
  STAKE_STATES = %w[none logged owed paid waived burning burned defaulted].freeze

  belongs_to :intention
  belongs_to :judged_by, class_name: "Principal"

  validates :week, :realm, :evidence, presence: true
  validates :week, uniqueness: { scope: :intention_id }
  validates :outcome, inclusion: { in: OUTCOMES }
  validates :stake_state, inclusion: { in: STAKE_STATES }
  validates :evidence, length: { maximum: 4000 }

  before_create { self.id ||= ULID.generate }

  scope :owed, -> { where(stake_state: "owed") }

  def owed?
    stake_state == "owed"
  end

  def disputed?
    disputed_at.present?
  end

  def payable?(now = Time.current)
    owed? && stake_due_at.present? && stake_due_at <= now
  end

  def as_json(*)
    { "id" => id, "intention" => intention.name, "week" => week.iso8601, "week_ends" => (week + 6).iso8601,
      "value" => value&.to_f, "outcome" => outcome,
      "threshold" => terms["threshold"].to_f, "direction" => terms["direction"], "unit" => terms["unit"],
      "stake_owed" => stake_owed.to_f, "currency" => terms["currency"], "stake_state" => stake_state,
      "stake_due_at" => (stake_due_at.utc.iso8601 if owed?), "dispute" => dispute.presence,
      "ruling" => ruling && { "ruling" => ruling, "by" => ruled_by, "reason" => ruling_reason },
      "paid_to" => stake_recipient, "receipt" => stake_receipt&.dig("text"), "burn_tx" => stake_receipt&.dig("tx"),
      "stake_settled_at" => stake_settled_at&.utc&.iso8601, "failed_attempts" => stake_attempts.size.nonzero?,
      "evidence" => evidence, "judged_by" => judged_by.name, "judged_at" => created_at.utc.iso8601, "realm" => realm }.compact
  end
end
