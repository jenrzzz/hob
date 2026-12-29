# One ask by an agent, its decision, and what came of it. Never deleted:
# this table is the sentinel's audit log.
#
#   status   pending    waiting for a person (decision: escalate or effect confirm)
#            executing  approved; a poll-venue mission is doing the work
#            completed  approved and done; `result` holds the outcome
#            failed     approved but execution failed; `error` says why
#            denied     refused by policy, limit, constraint, realm, reviewer, or a person
#
# `realm` is where it was asked from, and the row is kept there. `release`
# is set when it would land in a lower realm and the agent's grant lets it
# (Sentinel::Release): the request then runs at `release.to`.
class SentinelRequest < ApplicationRecord
  STATUSES = %w[pending executing completed failed denied].freeze
  DECISIONS = %w[allow deny escalate].freeze
  DECIDERS = %w[policy limit constraint realm reviewer release claim plugin human].freeze

  belongs_to :principal
  belongs_to :capability
  belongs_to :decider, class_name: "Principal", optional: true
  has_one :authorization_claim

  validates :status, inclusion: { in: STATUSES }
  validates :decision, inclusion: { in: DECISIONS }, allow_nil: true
  validates :decided_by, inclusion: { in: DECIDERS }, allow_nil: true
  validates :realm, presence: true

  before_create { self.id ||= ULID.generate }

  # Images the handler handed back as this request ran (a console's screen,
  # KVM.md), for the caller waiting on it. Never stored: a later read of the
  # row has none.
  attr_writer :images

  def images
    @images || []
  end
  # The contract it was asked against (PLUGINS.md, section 7): a webhook
  # capability's contract that changes before it runs is not the one that
  # was approved, and it is not delivered (Sentinel::Webhook).
  before_create { self.contract_revision ||= capability&.contract_revision }

  scope :pending, -> { where(status: "pending") }
  scope :recent, -> { order(created_at: :desc) }
  scope :since, ->(time) { where(created_at: time..) }
  # Requests that consumed the agent's allowance: anything not refused outright.
  scope :counted, -> { where.not(status: "denied") }

  def pending?
    status == "pending"
  end

  def settled?
    %w[completed failed denied].include?(status)
  end

  def released?
    release.present?
  end

  # The realm it runs at: where it was released to, or where it was asked from.
  def acting_realm
    release&.dig("to").presence || realm
  end

  def mission
    mission_id && Mission.find_by(id: mission_id)
  end

  def ref
    "sentinel/#{id}"
  end

  # The agent's own rule for this capability, as it stands now.
  def held_grant
    SentinelPolicy.find_by(principal: principal, capability: capability.name)
  end

  # The same agent's other asks of the same capability, newest first.
  def related
    self.class.where(principal: principal, capability: capability).where.not(id: id).recent
  end

  def decide!(decision:, decided_by:, rationale:, decider: nil, review: nil, release: nil)
    attrs = { decision: decision, decided_by: decided_by, rationale: rationale, decider: decider, decided_at: Time.current }
    attrs[:review] = review if review
    attrs[:release] = release if release
    attrs[:status] = decision == "deny" ? "denied" : "pending"
    update!(attrs)
  end

  def finish!(result)
    update!(status: "completed", result: result, executed_at: Time.current, error: nil)
  end

  def fail!(message)
    update!(status: "failed", error: message.to_s.truncate(2000), executed_at: Time.current)
  end
end
