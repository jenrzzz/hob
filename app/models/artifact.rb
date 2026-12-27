# Something an agent made for a person to look at (ARTIFACTS.md): a
# write-up, a web page, a picture, a table of data. Written only by
# Artifacts.
#
# `kind` is how it is shown and what a remark can point at, and follows from
# the first version's media type; it does not change, so a remark's anchor
# means the same thing on every version. `status` is where its review
# stands: `review` (a person has not answered the current version),
# `changes` (they asked for some), `accepted`. A new version puts it back
# in `review`. `realm` never changes: moving it is declassification.
class Artifact < ApplicationRecord
  KINDS = %w[text page image data].freeze
  STATUSES = %w[review changes accepted].freeze
  TITLE_LIMIT = 200
  DESCRIPTION_LIMIT = 4000

  belongs_to :made_by, class_name: "Principal"
  belongs_to :reviewer, class_name: "Principal", optional: true
  belongs_to :decided_by, class_name: "Principal", optional: true
  belongs_to :retracted_by, class_name: "Principal", optional: true
  has_many :versions, class_name: "ArtifactVersion", dependent: :delete_all
  has_many :remarks, class_name: "ArtifactRemark", dependent: :delete_all

  validates :title, presence: true, length: { maximum: TITLE_LIMIT }
  validates :description, length: { maximum: DESCRIPTION_LIMIT }
  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :realm, presence: true
  validate :for_a_person
  validate :fixed_once_made, on: :update

  before_create { self.id ||= ULID.generate }

  scope :live, -> { where(retracted_at: nil) }
  scope :retracted, -> { where.not(retracted_at: nil) }

  def retracted?
    retracted_at.present?
  end

  def as_json(*)
    { "id" => id, "title" => title, "kind" => kind, "description" => description, "version" => version,
      "status" => status, "made_by" => { "principal" => made_by.name, "surface" => surface }.compact,
      "for" => reviewer&.name, "decided_by" => decided_by&.name, "decided_at" => decided_at&.utc&.iso8601,
      "links" => links.presence, "realm" => realm, "url" => Artifacts.url(self),
      "created_at" => created_at&.utc&.iso8601, "updated_at" => updated_at&.utc&.iso8601 }.compact
  end

  private

  def for_a_person
    errors.add(:reviewer, "must be a person") if reviewer && !reviewer.trusted?
  end

  def fixed_once_made
    %w[kind realm].each { |field| errors.add(field, "cannot be changed once an artifact exists") if will_save_change_to_attribute?(field) }
  end
end
