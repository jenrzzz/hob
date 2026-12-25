# Changing a herald key's permissions and scope (TEXTS.md; herald's
# admin-only /v1/keys), for /admin/herald_keys and the companion app: what a
# key may do and which chats and people it may see, without rotating its
# token. Every accepted change is logged to HeraldKeyChange, with herald's
# own answer as the "before".
module HeraldKeys
  PERMISSIONS = %w[read send].freeze

  class Invalid < StandardError; end

  module_function

  def backends = TextBackend.where(kind: "herald").order(:name)
  def history = HeraldKeyChange.recent.includes(:text_backend, :decider).limit(20)

  # Every key a herald has, as it has them now.
  def list(backend_name)
    backend = backends.find_by(name: backend_name) or raise Invalid, "No such herald."
    admin_token = ENV["HERALD_ADMIN_TOKEN"]
    raise Invalid, "HERALD_ADMIN_TOKEN is not set in hob's environment, so herald's keys can't be read or changed." if admin_token.blank?

    backend.adapter.keys(admin_token: admin_token)
  rescue Texts::Error => e
    raise Invalid, "Couldn't read #{backend.name}'s keys from herald: #{e.message}"
  end

  # -> the HeraldKeyChange
  def change!(backend:, key_name:, permissions:, chats:, handles:, unscoped:, rationale:, by:)
    row = backends.find_by(name: backend) or raise Invalid, "Pick a herald."
    key_name = key_name.to_s.strip
    raise Invalid, "Enter the herald key's name." if key_name.blank?

    permissions = Array(permissions).map(&:to_s) & PERMISSIONS
    raise Invalid, "Check read, send, or both: a key needs a permission." if permissions.empty?

    scope = parse_scope(chats, handles, unscoped: unscoped)
    admin_token = ENV["HERALD_ADMIN_TOKEN"]
    raise Invalid, "HERALD_ADMIN_TOKEN is not set in hob's environment." if admin_token.blank?

    herald = row.adapter
    before = herald.key(key_name, admin_token: admin_token)
    after = herald.update_key(key_name, permissions: permissions, scope: scope, admin_token: admin_token, actor: by.name)
    HeraldKeyChange.create!(text_backend: row, key_name: key_name, decider: by, key_before: before.slice("permissions", "scope"),
                            key_after: after.slice("permissions", "scope"), rationale: rationale.presence)
  rescue Texts::NotFound => e
    raise Invalid, "herald: #{e.message}"
  rescue Texts::Invalid => e
    raise Invalid, "herald refused the change: #{e.message}"
  rescue Texts::Forbidden, Texts::Unavailable => e
    raise Invalid, e.message
  end

  # Chats and handles, one per line each, trimmed (herald matches handles
  # however they are written, so they are left as typed). A blank line
  # among them is rejected rather than dropped, as for gofer's domains.
  # Both empty needs `unscoped`: that opens the key to every chat, a
  # meaningfully different request from "nothing typed yet". nil is no scope.
  def parse_scope(chats, handles, unscoped:)
    lists = { "chats" => chats, "handles" => handles }.transform_values { |raw| raw.to_s.split("\n").map(&:strip) }
    blank = lists.find { |_, entries| entries.any?(&:blank?) }
    raise Invalid, "Remove the blank line among the #{blank.first}." if blank

    scope = lists.reject { |_, entries| entries.empty? }
    raise Invalid, "Enter at least one chat or handle, or check “every chat” to remove this key's scope." if scope.empty? && !unscoped
    raise Invalid, "“every chat” is checked; clear the chats and handles too, or uncheck it." if scope.any? && unscoped

    scope.presence
  end

  def describe(key)
    scope = key["scope"]
    where = scope.blank? ? "every chat" : scope.map { |kind, values| "#{kind} #{values.join(', ')}" }.join("; ")
    "#{Array(key['permissions']).join(', ')}; #{where}"
  end
end
