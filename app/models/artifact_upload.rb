# A one-use address for an artifact's bytes (ARTIFACTS.md): what
# artifacts.upload agreed to, waiting for the file. Only the token's digest
# is kept. Good for one publish, for TTL; written only by Artifacts.
class ArtifactUpload < ApplicationRecord
  TTL = 15.minutes
  KEEP = 1.day # how long a spent or lapsed one stays, to answer "what happened to it"

  belongs_to :principal

  validates :token_digest, :realm, :expires_at, presence: true

  before_create { self.id ||= ULID.generate }

  # -> [the row, the raw token for the URL]
  def self.issue!(attrs:, by:, realm:)
    where(expires_at: ...KEEP.ago).delete_all
    token = "up_#{SecureRandom.urlsafe_base64(32)}"
    upload = create!(token_digest: ApiKey.digest(token), attrs: attrs, principal: by.principal, surface: by.surface,
                     sentinel_request_id: by.request_id, mission_id: by.mission_id, realm: realm,
                     expires_at: TTL.from_now, created_at: Time.current)
    [ upload, token ]
  end

  # Take the token's upload, if it is there, unused and in time. Two
  # requests with one token: one of them gets it.
  def self.claim(token)
    upload = find_by(token_digest: ApiKey.digest(token.to_s)) or return nil
    claimed = where(id: upload.id, used_at: nil).where(expires_at: Time.current..).update_all(used_at: Time.current)
    claimed == 1 ? upload.reload : nil
  end

  # Nothing was published after all: the address is good again, until its time.
  def release!
    update_columns(used_at: nil)
  end

  def self.path(token)
    "/v1/artifact_uploads/#{token}"
  end

  def writer
    Artifacts::Writer.new(principal: principal, surface: surface, request_id: sentinel_request_id, mission_id: mission_id)
  end
end
