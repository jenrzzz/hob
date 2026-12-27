# One version of an Artifact (ARTIFACTS.md): its bytes, what they are, and
# who published them through what. Never rewritten: a change is the next
# version. `realm` is the artifact's, copied so RLS needs no join.
class ArtifactVersion < ApplicationRecord
  NOTE_LIMIT = 2000

  belongs_to :artifact
  belongs_to :made_by, class_name: "Principal"

  validates :version, :media_type, :digest, :realm, presence: true
  validates :note, length: { maximum: NOTE_LIMIT }

  before_create { self.id ||= ULID.generate }

  # Everything but the bytes, for a list or a history.
  scope :light, -> { select(column_names - %w[bytes]) }

  # The bytes as the text they are; nil for a picture.
  def text
    return nil if media_type.start_with?("image/")

    bytes.dup.force_encoding(Encoding::UTF_8)
  end

  def as_json(*)
    { "version" => version, "media_type" => media_type, "filename" => filename, "size" => size, "digest" => digest,
      "note" => note, "made_by" => { "principal" => made_by.name, "surface" => surface }.compact,
      "created_at" => created_at&.utc&.iso8601 }.compact
  end
end
