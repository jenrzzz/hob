# A show hob produces (CASTS.md): who hosts it, how it sounds, and the secret
# address a podcast app subscribes to. What differs between shows is `config`;
# everything a show doesn't say comes from DEFAULTS.
class Cast < ApplicationRecord
  has_many :episodes, class_name: "CastEpisode", dependent: :destroy

  SLUG = /\A[a-z0-9][a-z0-9-]{0,62}\z/
  VOICINGS = %w[dialogue lines].freeze

  # Two voices every ElevenLabs account has (George and Sarah). A show
  # worth keeping names its own.
  DEFAULTS = {
    "hosts" => [
      { "key" => "a", "name" => "Marlowe", "voice_id" => "JBFqnCBsd6RMkjVDRZzb",
        "character" => "Dry, well-read, a little world-weary. Wants to know who benefits and what it will actually change. " \
                       "Funny by understatement. Gets openly delighted by a good detail." },
      { "key" => "b", "name" => "Pip", "voice_id" => "EXAVITQu4vr4xnSDxMaL",
        "character" => "Quick, curious, easily excited and not embarrassed about it. Asks the question a listener would. " \
                       "Teases Marlowe, pushes back when they are being too cynical, and laughs easily." }
    ],
    "minutes" => 8,
    "max_characters" => 9_000,
    "voicing" => "dialogue",
    "theme" => "Warm, lightly jazzy morning-radio theme: brushed drums, upright bass, a bright Rhodes piano hook, " \
               "one muted trumpet answering it. Unhurried and a little mischievous. A clear melodic hook in the first four seconds.",
    "theme_seconds" => 40,
    "stingers" => [
      "Short bright marimba and vibraphone flourish, three rising notes, radio transition sting, clean and dry",
      "Quick soft tape rewind whoosh ending in a single warm upright bass note, radio transition",
      "Two-note muted trumpet tag with a brushed snare flick, playful radio transition sting"
    ],
    "stinger_seconds" => 2.5,
    "keep" => 30,
    "language" => "en",
    "author" => "hob",
    "audience" => nil,
    "image_url" => nil,
    # Agents who hand over a recorded segment of their own for an edition
    # (Casts::Segments): [{ key, name, principal, max_seconds }].
    "guests" => [],
    # The listener's own part of the show (Casts::Household): { whose }, a
    # person's name. Who they owe, and how what the last show named came out.
    "household" => nil
  }.freeze

  GUEST_SECONDS = 10..300
  GUEST_SECONDS_DEFAULT = 120

  CONFIG_KEYS = DEFAULTS.keys.freeze

  validates :slug, presence: true, uniqueness: true, format: { with: SLUG, message: "is lowercase letters, digits and hyphens" }
  validates :title, :realm, :token, presence: true
  validate :config_makes_sense

  before_validation { self.token ||= self.class.new_token }
  before_create { self.id ||= ULID.generate }

  def self.new_token
    SecureRandom.urlsafe_base64(24)
  end

  def setting(name)
    value = config[name.to_s]
    value.nil? ? DEFAULTS[name.to_s] : value
  end

  def hosts
    setting(:hosts).map(&:stringify_keys)
  end

  def host(key)
    hosts.find { |h| h["key"] == key.to_s } || hosts.first
  end

  # [{ "key", "name", "principal", "max_seconds" }], max_seconds filled in.
  def guests
    Array(setting(:guests)).map { |g| { "max_seconds" => GUEST_SECONDS_DEFAULT }.merge(g.stringify_keys.compact) }
  end

  def guest(key)
    guests.find { |g| g["key"] == key.to_s }
  end

  # { "whose" => a person's name }, or nil when the show has no household part.
  def household
    setting(:household)&.stringify_keys
  end

  def rotate_token!
    update!(token: self.class.new_token)
  end

  private

  def config_makes_sense
    unknown = config.keys - CONFIG_KEYS
    errors.add(:config, "has unknown keys #{unknown.join(', ')} (known: #{CONFIG_KEYS.join(', ')})") if unknown.any?
    errors.add(:config, "voicing is one of #{VOICINGS.join(', ')}") unless VOICINGS.include?(setting(:voicing))
    errors.add(:config, "minutes is between 1 and 30") unless setting(:minutes).to_i.between?(1, 30)
    errors.add(:config, "max_characters is between 500 and 40000") unless setting(:max_characters).to_i.between?(500, 40_000)
    errors.add(:config, "stingers is a list of sound descriptions") unless setting(:stingers).is_a?(Array) && setting(:stingers).all?(String)

    list = setting(:hosts)
    unless list.is_a?(Array) && list.size.between?(1, 4) && list.all?(Hash)
      return errors.add(:config, "hosts is a list of one to four { key, name, voice_id, character }")
    end

    list.each do |host|
      missing = %w[key name voice_id].select { |k| host[k].blank? && host[k.to_sym].blank? }
      errors.add(:config, "host #{host['name'] || host['key'] || '?'} needs #{missing.join(', ')}") if missing.any?
    end
    keys = list.map { |h| h["key"] || h[:key] }
    errors.add(:config, "hosts need different keys") if keys.uniq.size != keys.size
    guests_make_sense(keys)
    household_makes_sense
  end

  def household_makes_sense
    block = setting(:household)
    return if block.nil?
    return errors.add(:config, "household is { whose }: the person the show is for") unless block.is_a?(Hash) && block.keys.map(&:to_s) == %w[whose]

    whose = block.stringify_keys["whose"]
    errors.add(:config, "household's whose names a person in the household") unless whose.is_a?(String) && Principal.find_by(name: whose)&.trusted?
  end

  def guests_make_sense(host_keys)
    list = setting(:guests)
    unless list.is_a?(Array) && list.size <= 4 && list.all?(Hash)
      return errors.add(:config, "guests is a list of up to four { key, name, principal, max_seconds }")
    end

    list = list.map(&:stringify_keys)
    list.each do |guest|
      missing = %w[key name principal].select { |k| guest[k].blank? }
      errors.add(:config, "guest #{guest['name'] || guest['key'] || '?'} needs #{missing.join(', ')}") if missing.any?
      seconds = guest["max_seconds"]
      next if seconds.nil? || (seconds.is_a?(Numeric) && GUEST_SECONDS.cover?(seconds))

      errors.add(:config, "guest #{guest['key']}'s max_seconds is between #{GUEST_SECONDS.min} and #{GUEST_SECONDS.max}")
    end
    keys = list.map { |g| g["key"] }
    errors.add(:config, "guests need different keys") if keys.uniq.size != keys.size
    errors.add(:config, "a guest's key may not be a host's") if keys.intersect?(host_keys.map(&:to_s))
  end
end
