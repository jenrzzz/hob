# One e-ink device in the house (DISPLAY.md): a TRMNL that hob serves as its
# BYOS server, or an Xteink running salver that pulls from hob. A screen
# shows one frame at a time from its rotation, unless a post interrupts it;
# a reader receives the post, an EPUB, at its next wake.
#
# Or a page in a browser (HOME.md): a `browser` display is a screen with
# room for everything, so its rotation is a layout, every board at once with
# its live posts above them. No device pulls it and limner never draws it;
# a signed-in person opens it at /home.
#
# Not realm-scoped. A display is a destination: any agent may know it is
# there, and what it may show is capped by `realm`. What is on it (posts,
# boards, frames) is realm-scoped.
#
# The token is the secret in the device's URLs (it cannot send a bearer key
# when it fetches an image) and, for a TRMNL, its Access-Token as well.
class Display < ApplicationRecord
  NAME_FORMAT = /\A[a-z0-9]+(?:[_-][a-z0-9]+)*\z/
  KINDS = %w[trmnl salver browser].freeze
  ROLES = %w[screen reader].freeze
  STATUSES = %w[pending active revoked].freeze
  ROTATIONS = [ 0, 90, 180, 270 ].freeze

  # What a panel can print (DISPLAY.md, "Inks"): black and white, greys, or
  # black, white, red and yellow. A frame is drawn for its display's inks.
  PALETTES = %w[bw grey4 grey16 bwry].freeze
  GREYS = { 1 => "bw", 2 => "grey4", 4 => "grey16" }.freeze

  # What each model is, as it leaves the box: the page a frame is laid out
  # on (width and height at rotate 0, in CSS pixels), its kind, and what it
  # does by default. `scale` is the panel's pixels to each of the page's, so
  # a dense panel is drawn finer and not smaller; `palette` its inks, when
  # they are not the greys of `depth`, and `palettes` the ones a person may
  # choose for it (an Xteink's are bw and grey4); `format` and `max_bytes`
  # what its firmware will take.
  MODELS = {
    "trmnl_og" => { "kind" => "trmnl", "width" => 800, "height" => 480, "roles" => %w[screen], "max_sleep" => 300,
                    "palettes" => %w[bw grey4] },
    # The OG with a four-colour panel. Its firmware takes a PNG of at most 90 kB.
    "trmnl_og_bwry" => { "kind" => "trmnl", "width" => 800, "height" => 480, "roles" => %w[screen], "max_sleep" => 300,
                         "palette" => "bwry", "palettes" => %w[bwry bw], "format" => "png", "max_bytes" => 90_000 },
    # 10.3 inches, 1872x1404, sixteen greys: twice the OG's pixels to the inch,
    # so the page is 936x702 and every pixel of it is four of the panel's.
    "trmnl_x" => { "kind" => "trmnl", "width" => 936, "height" => 702, "scale" => 2, "depth" => 4, "roles" => %w[screen],
                   "max_sleep" => 300, "palettes" => %w[grey16 grey4 bw], "format" => "png", "max_bytes" => 750_000 },
    "xteink_x3" => { "kind" => "salver", "width" => 528, "height" => 792, "roles" => %w[reader], "max_sleep" => 86_400 },
    "xteink_x4" => { "kind" => "salver", "width" => 480, "height" => 800, "roles" => %w[reader], "max_sleep" => 86_400 },
    "xteink_x4c" => { "kind" => "salver", "width" => 480, "height" => 800, "roles" => %w[reader], "max_sleep" => 86_400 },
    "xteink_x4pro" => { "kind" => "salver", "width" => 480, "height" => 800, "roles" => %w[screen reader], "max_sleep" => 300 },
    # A page, not a panel: the size is nominal (the page lays itself out), and
    # max_sleep is the longest an open page goes without asking again.
    "browser" => { "kind" => "browser", "width" => 1440, "height" => 900, "roles" => %w[screen], "max_sleep" => 60 }
  }.freeze

  MIN_SLEEP = 60          # salver clamps to a minute; a TRMNL would take less, but nothing needs it
  MAX_SLEEP = 26 * 3600   # salver's own ceiling
  LOG_KEPT = 50

  belongs_to :owner, class_name: "Principal", optional: true
  has_many :posts, class_name: "DisplayPost", dependent: :destroy
  has_many :frames, class_name: "DisplayFrame", dependent: :delete_all

  validates :name, uniqueness: true, format: { with: NAME_FORMAT }, allow_nil: true
  validates :name, :owner, presence: true, if: :active?
  validates :kind, inclusion: { in: KINDS }
  validates :model, inclusion: { in: MODELS.keys }
  validates :status, inclusion: { in: STATUSES }
  validates :rotate, inclusion: { in: ROTATIONS }
  validates :depth, inclusion: { in: GREYS.keys }
  validates :width, :height, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 2000 }
  validates :max_sleep, numericality: { only_integer: true, greater_than_or_equal_to: MIN_SLEEP, less_than_or_equal_to: MAX_SLEEP }
  validates :token, presence: true, uniqueness: true
  validate :roles_known
  validate :realm_known
  validate :owned_by_a_person
  validate :rotation_shape

  before_validation :fill_from_model, on: :create
  before_validation { self.token ||= self.class.new_token }
  before_create { self.id ||= ULID.generate }

  scope :active, -> { where(status: "active") }
  scope :live, -> { where(status: %w[pending active]) }

  def self.new_token
    SecureRandom.urlsafe_base64(24)
  end

  # A TRMNL's friendly id: six characters, no look-alikes, on its setup screen.
  def self.new_friendly_id
    alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789".chars
    loop do
      candidate = Array.new(6) { alphabet.sample(random: SecureRandom) }.join
      break candidate unless exists?(friendly_id: candidate)
    end
  end

  # The device's token, when it is long enough to be one: the lookup every
  # device route starts with. Revoked displays are found, so they can be told.
  def self.by_token(token)
    token = token.to_s
    token.length >= 16 ? find_by(token: token) : nil
  end

  def active?
    status == "active"
  end

  def pending?
    status == "pending"
  end

  def revoked?
    status == "revoked"
  end

  def screen?
    roles.include?("screen")
  end

  def reader?
    roles.include?("reader")
  end

  def trmnl?
    kind == "trmnl"
  end

  def salver?
    kind == "salver"
  end

  def browser?
    kind == "browser"
  end

  # The panel's own size, in its own pixels, after rotation: what the image file is.
  def panel_size
    across, down = width * scale, height * scale
    rotate % 180 == 0 ? [ across, down ] : [ down, across ]
  end

  # The panel's pixels to each pixel of the page a frame is laid out on.
  def scale
    MODELS.dig(model, "scale") || 1
  end

  # Its inks: one of PALETTES. The one a person chose for it
  # (Displays.configure!), or its model's, or the greys of its depth.
  def palette
    config["palette"].presence || MODELS.dig(model, "palette") || GREYS.fetch(depth, "bw")
  end

  # The inks a person may choose for it: fewer than the panel has is a
  # faster, cleaner redraw. A browser has none to choose.
  def palettes
    return [] if browser?

    MODELS.dig(model, "palettes") || %w[bw grey4]
  end

  def colour?
    palette == "bwry"
  end

  # What its firmware reads: a BMP, or a PNG where it must be one. A TRMNL
  # takes greys only as a PNG.
  def frame_format
    MODELS.dig(model, "format") || (trmnl? && palette != "bw" ? "png" : "bmp")
  end

  # The largest image its firmware will take, when it says.
  def max_frame_bytes
    MODELS.dig(model, "max_bytes")
  end

  # A large page has room for a fourth column, and for more to read.
  def roomy?
    [ width, height ].min >= 600
  end

  def label
    name || "#{model} #{friendly_id || id}".strip
  end

  def realm_rank
    Realm.rank_of(realm)
  end

  # Whether something at `realm` may appear here.
  def allows?(other_realm)
    rank = self.class.rank(other_realm)
    !rank.nil? && rank <= realm_rank
  end

  # A realm's rank, or nil for no such realm.
  def self.rank(slug)
    Realm.rank_of(slug.to_s)
  rescue ArgumentError
    nil
  end

  def rotate_token!
    update!(token: self.class.new_token)
  end

  # What the device said about itself on this wake.
  def seen!(battery_mv: nil, rssi: nil, firmware: nil)
    update_columns({ last_seen_at: Time.current, battery_mv: battery_mv, rssi: rssi, firmware: firmware.presence }
      .compact.merge(updated_at: Time.current))
  end

  def record_log!(entries)
    kept = (Array(log) + Array(entries).first(LOG_KEPT).map { |e| { "at" => Time.current.iso8601, "entry" => e } }).last(LOG_KEPT)
    update_columns(log: kept, updated_at: Time.current)
  end

  def as_json(*)
    { id: id, name: name, kind: kind, model: model, roles: roles, status: status, realm: realm,
      owner: owner&.name, width: width, height: height, scale: scale, palette: palette, rotate: rotate, depth: depth, max_sleep: max_sleep,
      rotation: rotation, friendly_id: friendly_id, battery_mv: battery_mv, rssi: rssi, firmware: firmware,
      last_seen_at: last_seen_at&.iso8601 }
  end

  private

  def fill_from_model
    spec = MODELS[model] or return
    self.kind ||= spec["kind"]
    self.width ||= spec["width"]
    self.height ||= spec["height"]
    self.depth = spec["depth"] if spec["depth"] && !depth_changed?
    self.roles = spec["roles"] if roles.blank?
    self.max_sleep = spec["max_sleep"] unless max_sleep_came_from_user?
  end

  def roles_known
    errors.add(:roles, "must be some of #{ROLES.join(', ')}") if roles.blank? || (roles - ROLES).any?
  end

  def realm_known
    errors.add(:realm, "is not a realm") unless self.class.rank(realm)
  end

  def owned_by_a_person
    errors.add(:owner, "must be a person") if owner && owner.kind != "human"
  end

  def rotation_shape
    Displays::Rotation.errors(rotation).each { |message| errors.add(:rotation, message) }
  end
end
