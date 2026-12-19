# A rendered image (DISPLAY.md, "Frames: limner"): one display's picture of
# one source, kept until the source changes or goes stale. Realm-scoped at
# the source's realm, so a frame is no more visible than what it shows.
#
# source         board:<id> | post:<id> | setup
# source_digest  of what was sent to limner: the same request is not sent twice
# digest         of the bytes: a TRMNL's filename, a salver ETag
class DisplayFrame < ApplicationRecord
  belongs_to :display

  before_create { self.id ||= ULID.generate }

  def self.digest_of(bytes)
    "sha256:#{Digest::SHA256.hexdigest(bytes)}"
  end

  # The digest without its prefix, for a filename or a URL.
  def hex
    digest.delete_prefix("sha256:")
  end

  def extension
    media_type == "image/png" ? "png" : "bmp"
  end
end
