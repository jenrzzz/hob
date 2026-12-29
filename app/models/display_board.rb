# Something worth showing on a screen (DISPLAY.md, "Boards and rotations"),
# defined once and drawn at whatever size the display is. A display's
# rotation names boards; a board above the display's realm cannot be in it,
# and RLS hides one above the reader's clearance.
#
# config, by kind:
#   view     { view: calendar | todos | clock, ...the view's options }
#            or, for a browser display only (HOME.md): waiting | agents
#   grafana  { dashboard, panel, vars, from, to }       limner holds the token
#   url      { url, css, wait: { selector, ms } }        limner holds the allowlist
#   html     { html } or { markdown }                    rendered with no network
#   image    { data: base64, media_type }
#   widgets  { title, columns, widgets: [...] }              Displays::Widgets; what agents make
#
# The owner is a person, or the agent that made the board (display.board.put).
class DisplayBoard < ApplicationRecord
  NAME_FORMAT = Display::NAME_FORMAT
  KINDS = %w[view grafana url html image widgets].freeze
  # Views a browser display alone can show (HOME.md): they are things to
  # act on or scroll, which a panel that redraws every few minutes is not.
  BROWSER_VIEWS = %w[waiting agents].freeze
  VIEWS = (%w[clock calendar todos] + BROWSER_VIEWS).freeze
  # Kinds whose picture can change without anything in hob changing: when
  # stale, they are rendered again whatever hob would send.
  VOLATILE = %w[grafana url].freeze
  IMAGE_TYPES = %w[image/png image/jpeg image/gif image/webp].freeze
  MAX_IMAGE = 2 * 1024 * 1024
  MAX_HTML = 200_000

  belongs_to :owner, class_name: "Principal"

  validates :name, presence: true, uniqueness: true, format: { with: NAME_FORMAT }
  validates :kind, inclusion: { in: KINDS }
  validates :stale_after, numericality: { only_integer: true, greater_than_or_equal_to: 60, less_than_or_equal_to: 86_400 }
  validate :realm_known
  validate :owned_by_a_person
  validate :config_shape

  before_validation { self.config = config.deep_stringify_keys if config.is_a?(Hash) }
  before_create { self.id ||= ULID.generate }

  def volatile?
    VOLATILE.include?(kind) || (kind == "widgets" && Displays::Widgets.volatile?(config))
  end

  # Whether only a browser display can show it.
  def browser_only?
    kind == "view" && BROWSER_VIEWS.include?(config["view"])
  end

  def owned_by?(principal)
    owner_id == principal&.id
  end

  def as_json(*)
    { id: id, name: name, kind: kind, realm: realm, owner: owner&.name, stale_after: stale_after,
      config: shown_config }
  end

  # The config without image bytes, which are only noise to whoever reads it.
  def shown_config
    case kind
    when "image" then config.except("data").merge("bytes" => config["data"].to_s.bytesize)
    when "widgets"
      config.merge("widgets" => Array(config["widgets"]).map do |widget|
        widget["type"] == "image" ? widget.except("data").merge("bytes" => widget["data"].to_s.bytesize) : widget
      end)
    else config
    end
  end

  # What a board's or a post's content must look like; [] when it is fine.
  # Shared with DisplayPost, whose content is a board's html, markdown or image.
  def self.content_errors(content)
    return [ "must be an object" ] unless content.is_a?(Hash)

    given = content.keys & %w[html markdown image]
    return [ "needs exactly one of html, markdown or image" ] unless given.size == 1

    case given.first
    when "html", "markdown"
      value = content[given.first]
      return [ "#{given.first} must be a string" ] unless value.is_a?(String) && value.present?
      return [ "#{given.first} is longer than #{MAX_HTML} characters" ] if value.length > MAX_HTML
    when "image"
      image_errors(content["image"])
    end || []
  end

  def self.image_errors(image)
    return [ "image must be { data: base64, media_type }" ] unless image.is_a?(Hash)
    return [ "image media_type must be one of #{IMAGE_TYPES.join(', ')}" ] unless IMAGE_TYPES.include?(image["media_type"])

    bytes = Base64.strict_decode64(image["data"].to_s)
    return [ "image is empty" ] if bytes.empty?
    return [ "image is #{bytes.bytesize} bytes; the limit is #{MAX_IMAGE}" ] if bytes.bytesize > MAX_IMAGE

    []
  rescue ArgumentError
    [ "image data must be base64" ]
  end

  private

  def realm_known
    errors.add(:realm, "is not a realm") unless Display.rank(realm)
  end

  def owned_by_a_person
    errors.add(:owner, "must be a person or an agent") if owner && !%w[human agent].include?(owner.kind)
  end

  def config_shape
    return errors.add(:config, "must be an object") unless config.is_a?(Hash)

    problems = case kind
    when "view"
      VIEWS.include?(config["view"]) ? [] : [ "view must be one of #{VIEWS.join(', ')}" ]
    when "grafana"
      config["dashboard"].is_a?(String) && config["dashboard"].present? && config["panel"].is_a?(Integer) ? [] : [ "grafana needs dashboard (a uid) and panel (a number)" ]
    when "url"
      config["url"].to_s.match?(%r{\Ahttps?://\S+\z}) ? [] : [ "url needs a url (http or https)" ]
    when "html"
      self.class.content_errors(config.slice("html", "markdown"))
    when "image"
      self.class.image_errors(config)
    when "widgets"
      Displays::Widgets.errors(config)
    else
      []
    end
    problems.each { |message| errors.add(:config, message) }
  end
end
