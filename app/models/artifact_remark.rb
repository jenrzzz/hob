# Something said about an Artifact (ARTIFACTS.md), on the version it was
# said of. A remark with no parent opens a thread; one with a parent answers
# it. `anchor` is where it points (a quote of the text, a region of a
# picture, a cell of a table; nil is the whole thing), `suggestion` is a
# redline (what the quoted text should say instead), and `verdict` marks the
# remark that closed a review. Never edited: a second thought is a reply.
# Only a thread's opening remark is resolved. Written only by Artifacts.
class ArtifactRemark < ApplicationRecord
  BODY_LIMIT = 10_000
  SUGGESTION_LIMIT = 20_000
  VERDICTS = %w[accepted changes].freeze

  belongs_to :artifact
  belongs_to :author, class_name: "Principal"
  belongs_to :resolved_by, class_name: "Principal", optional: true
  belongs_to :parent, class_name: "ArtifactRemark", optional: true
  has_many :replies, -> { order(:seq) }, class_name: "ArtifactRemark", foreign_key: :parent_id, inverse_of: :parent

  validates :version, :realm, presence: true
  validates :body, length: { maximum: BODY_LIMIT }
  validates :suggestion, length: { maximum: SUGGESTION_LIMIT }
  validates :verdict, inclusion: { in: VERDICTS }, allow_nil: true

  before_create { self.id ||= ULID.generate }

  scope :threads, -> { where(parent_id: nil) }
  scope :open, -> { threads.where(resolved_at: nil) }

  def resolved?
    resolved_at.present?
  end

  def as_json(*)
    { "id" => id, "version" => version, "reply_to" => parent_id,
      "author" => { "principal" => author.name, "kind" => author.trusted? ? "person" : author.kind, "surface" => surface }.compact,
      "body" => body.presence, "anchor" => anchor, "suggestion" => suggestion, "verdict" => verdict,
      "resolved" => (parent_id.nil? ? resolved? : nil), "resolved_by" => resolved_by&.name,
      "at" => created_at&.utc&.iso8601 }.compact
  end
end
