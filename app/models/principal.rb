class Principal < ApplicationRecord
  # agent: an external AI (SENTINEL.md) — its keys can only act through the
  # sentinel, never call the model-facing endpoints directly.
  KINDS = %w[human persona worker surface agent].freeze

  # It has keys, a sign-in or a past, so it stays (delete_unused!).
  class InUse < StandardError; end

  has_many :api_keys, dependent: :destroy
  has_many :devices, dependent: :destroy
  has_many :computers, dependent: :destroy
  has_many :sentinel_policies, dependent: :destroy
  has_many :sentinel_requests, dependent: :restrict_with_exception
  has_many :authorization_claims, dependent: :restrict_with_exception
  has_many :petitions, dependent: :restrict_with_exception
  has_many :missions, foreign_key: :assignee_id, inverse_of: :assignee, dependent: :restrict_with_exception
  has_many :sent_agent_messages, class_name: "AgentMessage", foreign_key: :sender_id, inverse_of: :sender,
                                 dependent: :restrict_with_exception
  has_many :received_agent_messages, class_name: "AgentMessage", foreign_key: :recipient_id, inverse_of: :recipient,
                                     dependent: :restrict_with_exception
  # A surface principal is a plugin installation's (PLUGINS.md); a person
  # may own personal ones.
  has_one :plugin, dependent: :restrict_with_exception
  has_many :owned_plugins, class_name: "Plugin", foreign_key: :owner_id, inverse_of: :owner, dependent: :restrict_with_exception
  has_many :situation_observations, foreign_key: :person_id, inverse_of: :person,
                                    dependent: :restrict_with_exception

  validates :kind, inclusion: { in: KINDS }
  validates :name, presence: true, uniqueness: true
  validates :max_clearance, presence: true
  # Where this principal hears about its missions: an ntfy topic URL (see
  # Notify). Blank means nobody is told; the principal finds out by polling.
  validates :channel, format: { with: %r{\Ahttps?://\S+\z}, message: "must be an http(s) URL" }, allow_blank: true
  normalizes :channel, with: ->(url) { url.to_s.strip.presence }
  # Who this is at the household's OIDC provider (the id token's `sub`), so a
  # person can sign in to the admin pages. Set with `hob:link`.
  validates :oidc_subject, uniqueness: true, allow_nil: true
  normalizes :oidc_subject, with: ->(sub) { sub.to_s.strip.presence }

  scope :agents, -> { where(kind: "agent") }

  # The lowest realm this agent may be heard in on hob's IRC (IRC.md, "The
  # floor"); nil is none. Never above what it is cleared for, or it could
  # be heard nowhere.
  validate :irc_floor_reachable, if: -> { irc_floor.present? }
  normalizes :irc_floor, with: ->(realm) { realm.to_s.strip.presence }

  def agent?
    kind == "agent"
  end

  # Whether a message travelling at `tier` may land in this agent's inbox:
  # one cleared above it takes them only once a person has opened it
  # (accepts_lower_messages, hob:inbox).
  def takes_messages_from?(tier)
    Realm.rank_of(max_clearance) <= Realm.rank_of(tier) || accepts_lower_messages?
  end

  # Whether this agent may be heard at `realm` on IRC.
  def heard_at?(realm)
    irc_floor.blank? || Realm.rank_of(realm) >= Realm.rank_of(irc_floor)
  end

  # Who may decide sentinel requests and manage policies: people, not the
  # agents being gated and not the surfaces the agents act through.
  def trusted?
    kind == "human"
  end

  # Trust consequences of a failed spot-check (SENTINEL.md, "User-
  # authorization claims"): every one of this agent's requests is denied at
  # the gate until a person reviews the incident and clears it. Named apart
  # from Ruby's own freeze/frozen? (ActiveRecord relies on those for record
  # mutability) so this never collides with them.
  def capabilities_frozen?
    capabilities_frozen_at.present?
  end

  def freeze_capabilities!(reason:)
    update!(capabilities_frozen_at: Time.current, capabilities_freeze_reason: reason.to_s.truncate(2000))
  end

  def unfreeze_capabilities!
    update!(capabilities_frozen_at: nil, capabilities_freeze_reason: nil)
  end

  # Removes one that never came to anything. The database is the judge of
  # that: every table that names a principal has a foreign key here, and none
  # cascades. So this is delete, not destroy, which would take its grants and
  # devices along; and a row the asker's clearance hides still counts.
  def delete_unused!
    raise InUse, "#{name} still has keys; revoke them first" if api_keys.exists?
    raise InUse, "#{name} can sign in; it is a person's" if oidc_subject.present?

    self.class.transaction(requires_new: true) { delete }
  rescue ActiveRecord::InvalidForeignKey => e
    table = e.message[/referenced from table "(\w+)"/, 1]
    raise InUse, "#{name} has been used#{" (#{table.humanize(capitalize: false)})" if table}, and hob keeps that record"
  end

  # The next `count` claim-backed requests are spot-checked regardless of
  # the random rate, after a claim failed its rubric or its spot-check
  # (Sentinel::Claims). Never lowers what is already owed. Both are single
  # UPDATEs, so concurrent requests can't read the same count and write
  # back a stale one.
  def start_claim_scrutiny!(count)
    self.class.where(id: id).update_all([ "claim_scrutiny_remaining = GREATEST(claim_scrutiny_remaining, ?)", count ])
    self.claim_scrutiny_remaining = self.class.where(id: id).pick(:claim_scrutiny_remaining)
    clear_attribute_change(:claim_scrutiny_remaining)
  end

  # Spends one owed check. -> true if one was owed (and is now spent).
  def consume_claim_scrutiny!
    spent = self.class.where(id: id).where("claim_scrutiny_remaining > 0")
                .update_all("claim_scrutiny_remaining = claim_scrutiny_remaining - 1")
    self.claim_scrutiny_remaining = self.class.where(id: id).pick(:claim_scrutiny_remaining)
    clear_attribute_change(:claim_scrutiny_remaining)
    spent.positive?
  end

  private

  def irc_floor_reachable
    if Realm.rank_of(irc_floor) > Realm.rank_of(max_clearance)
      errors.add(:irc_floor, "is above #{name}'s clearance (#{max_clearance})")
    end
  rescue ArgumentError
    errors.add(:irc_floor, "#{irc_floor} is not a realm")
  end
end
