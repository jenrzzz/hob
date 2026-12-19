# What an agent or a person put on a display (DISPLAY.md, "Posts"). On a
# screen it interrupts the rotation (or joins it) until it expires; in a
# reader it is a chapter of the post, the EPUB the reader pulls.
#
# `realm` is the clearance of the request that made it, and no post is
# above its display's realm: Displays.post! refuses one.
#
# content: { markdown } | { html } | { image: { data, media_type } }, and for
# a reader, also { url, extracted: html } from a page hob fetched. On a
# screen it may instead be { board: name }: that board, live, put up for a
# while (its frame is the board's own, drawn as the rotation draws it).
class DisplayPost < ApplicationRecord
  PRIORITIES = %w[interrupt rotate].freeze
  ROLES = Display::ROLES

  belongs_to :display
  belongs_to :author, class_name: "Principal"

  validates :title, presence: true, length: { maximum: 200 }
  validates :role, inclusion: { in: ROLES }
  validates :priority, inclusion: { in: PRIORITIES }
  validates :until, presence: true
  validate :content_shape

  before_validation { self.content = content.deep_stringify_keys if content.is_a?(Hash) }
  before_create { self.id ||= ULID.generate }

  scope :live, ->(at = Time.current) { where(cleared_at: nil).where("display_posts.until > ?", at) }
  scope :screen, -> { where(role: "screen") }
  scope :reader, -> { where(role: "reader") }

  def source
    "post:#{id}"
  end

  def board_name
    content["board"] if content.is_a?(Hash)
  end

  def clear!
    update!(cleared_at: Time.current)
  end

  def live?(at = Time.current)
    cleared_at.nil? && self.until > at
  end

  def as_json(*)
    kind = (content.keys & %w[markdown html image url board]).first
    { id: id, display: display.name, role: role, title: title, priority: priority, realm: realm,
      author: author&.name, content: kind, until: self.until.iso8601, cleared_at: cleared_at&.iso8601,
      created_at: created_at&.iso8601 }
  end

  private

  def content_shape
    if board_name
      errors.add(:content, "board is only for a screen") unless role == "screen"
      errors.add(:content, "a board post names the board and nothing else") unless content.keys == [ "board" ] && board_name.is_a?(String)
      return
    end
    if content.is_a?(Hash) && content.key?("url")
      errors.add(:content, "needs the page's extracted html") unless content["extracted"].is_a?(String)
      return
    end

    DisplayBoard.content_errors(content).each { |message| errors.add(:content, message) }
  end
end
