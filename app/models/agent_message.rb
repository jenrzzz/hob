# One agent's note to another on this instance (SENTINEL.md,
# hob.agent.message): plain text, delivered nowhere but the recipient's
# inbox here (a persona is woken to look, PersonaLife::Wake), stamped read
# when that inbox returns it, and kept for the household to audit. Never
# deleted. A surface a person has let write to the agent leaves its news here
# too (SurfaceMessages): it signs for it with its own `ref`, having no
# sentinel request, and is always named as the surface it is.
class AgentMessage < ApplicationRecord
  MAX_BODY = 500

  belongs_to :sender, class_name: "Principal"
  belongs_to :recipient, class_name: "Principal"

  validates :body, presence: true, length: { maximum: MAX_BODY }
  validates :sentinel_request_id, presence: true, unless: :from_surface?
  validates :ref, presence: true, if: :from_surface?
  validate :from_an_agent_or_a_surface, :to_an_agent

  before_create { self.id ||= ULID.generate }

  scope :to, ->(principal) { where(recipient: principal) }
  scope :unread, -> { where(read_at: nil) }
  scope :since, ->(time) { where(created_at: time..) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  def read?
    read_at.present?
  end

  def from_surface?
    sender&.kind == "surface"
  end

  # Who wrote it: the agent's name, or the surface's namespace ("kat", of
  # the principal plugin:kat).
  def from
    from_surface? ? sender.name.delete_prefix(Plugin::PRINCIPAL_PREFIX) : sender.name
  end

  # The same in a sentence, where a surface is never to be taken for an
  # agent or a person of its name.
  def from_in_words
    from_surface? ? "the #{from} surface" : from
  end

  private

  def from_an_agent_or_a_surface
    errors.add(:sender, "must be an agent or a surface") if sender && !sender.agent? && !from_surface?
  end

  # Never addressed to a person.
  def to_an_agent
    errors.add(:recipient, "must be an agent") if recipient && !recipient.agent?
  end
end
