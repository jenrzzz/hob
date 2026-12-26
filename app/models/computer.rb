# A computer that reports which app its person is using (DAYBOOK.md,
# "Computers"). Its token is not an ApiKey, so it reaches the report
# endpoint and nothing else.
class Computer < ApplicationRecord
  PLATFORMS = %w[windows macos].freeze

  belongs_to :principal

  scope :paired, -> { where.not(token_digest: nil) }

  def self.authenticate(token)
    paired.find_by(token_digest: ApiKey.digest(token)) if token.present?
  end

  # What its spans and lines are filed under: the same after it is paired again.
  def surface = "desk:#{name}"

  def as_json(*)
    { "id" => id, "name" => name, "platform" => platform, "last_seen_at" => last_seen_at&.utc&.iso8601,
      "browsed_at" => browsed_at&.utc&.iso8601 }
  end
end
