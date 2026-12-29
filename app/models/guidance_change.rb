# One edit to a sentinel_policies grant's guidance text (SENTINEL.md,
# "Policies"): the reviewer-facing scope of an already-held capability,
# widened or narrowed after the grant. Never deleted: with petitions and
# sentinel_requests, the audit trail — who approved it, when, the old text,
# the new text, and whether it came from a petition approval or an admin
# edit (`source`).
#
# A change to the grant's argument constraints (the collection pattern a
# records grant admits, say) is logged the same way: old_constraints and
# new_constraints are set only when the constraints changed, and the
# guidance columns then still show the text before and after (equal when
# only the constraints moved). So is a person's change to its effect, in
# old_effect and new_effect, and to its release (how far down the agent's
# words may go, SENTINEL.md "Releases"), in old_release and new_release.
class GuidanceChange < ApplicationRecord
  SOURCES = %w[petition admin].freeze
  DECIDERS = %w[steward human].freeze

  belongs_to :sentinel_policy
  belongs_to :petition, optional: true
  belongs_to :decider, class_name: "Principal", optional: true

  validates :source, inclusion: { in: SOURCES }
  validates :decided_by, inclusion: { in: DECIDERS }
  validate :decider_is_human

  before_create { self.id ||= ULID.generate }

  scope :recent, -> { order(created_at: :desc) }

  def guidance_changed?
    old_guidance != new_guidance
  end

  def effect_changed?
    new_effect.present?
  end

  def release_changed?
    !new_release.nil?
  end

  def constraints_changed?
    !new_constraints.nil?
  end

  private

  def decider_is_human
    errors.add(:decider, "must be a person") if decider && !decider.trusted?
  end
end
