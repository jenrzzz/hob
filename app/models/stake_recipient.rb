# Somewhere a broken week's stake is paid (INTENTIONS.md, "The stake"): a
# committee the person would hate to fund, by its donation form. `domains`
# is where a payment visit may go and the only place the card is typed: the
# form's own host, and its payment processor's when that is elsewhere.
#
# What it is cannot be changed once made (name, url, domains): pointing an
# old name at a friendlier cause would be a loosening with no delay. It can
# be disabled, and a new one made.
class StakeRecipient < ApplicationRecord
  NAME = /\A[a-z0-9][a-z0-9._-]{0,63}\z/
  DOMAIN = /\A[a-z0-9-]+(\.[a-z0-9-]+)+\z/
  FIXED = %w[name url domains].freeze

  belongs_to :created_by, class_name: "Principal", optional: true

  validates :name, format: { with: NAME, message: "is lowercase letters, digits, '.', '_' and '-'" }, uniqueness: true
  validates :title, :realm, presence: true
  validates :url, format: { with: %r{\Ahttps://\S+\z}, message: "is an https URL" }
  validates :yearly_cap, numericality: { greater_than: 0 }, allow_nil: true
  validate :domains_hold_the_form, :what_it_is_stays

  before_validation { self.domains = ([ host ] + Array(domains)).compact.map { |d| d.to_s.strip.downcase }.reject(&:blank?).uniq }
  before_create { self.id ||= ULID.generate }

  scope :enabled, -> { where(enabled: true) }

  def host
    URI(url.to_s).host
  rescue URI::InvalidURIError
    nil
  end

  # Whether `address` (a URL) is somewhere this recipient's form lives.
  def holds?(address)
    visited = URI(address.to_s).host.to_s.downcase
    domains.any? { |domain| visited == domain || visited.end_with?(".#{domain}") }
  rescue URI::InvalidURIError
    false
  end

  def as_json(*)
    { "name" => name, "title" => title, "url" => url, "domains" => domains, "note" => note.presence,
      "yearly_cap" => yearly_cap&.to_f, "enabled" => enabled, "realm" => realm }.compact
  end

  private

  def domains_hold_the_form
    errors.add(:domains, "are bare host names (secure.example.org)") unless domains.all? { |domain| domain.match?(DOMAIN) }
  end

  def what_it_is_stays
    return if new_record?

    (FIXED & changed).each { |field| errors.add(field, "cannot be changed; disable this one and make another") }
  end
end
