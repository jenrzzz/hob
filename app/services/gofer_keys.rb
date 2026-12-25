# Editing a gofer key's domain allowlist (BROWSE.md, gofer's admin-only
# PATCH /v1/keys/:name), for /admin/gofer_keys and the companion app: widens
# or narrows where a browsing key may go, without rotating its token. Every
# accepted change is logged to GoferKeyChange.
module GoferKeys
  class Invalid < StandardError; end

  module_function

  def browsers = Browser.where(kind: "gofer").order(:name)
  def history = GoferKeyChange.recent.includes(:browser, :decider).limit(20)

  # What a browser's own key can say about itself. gofer has no endpoint to
  # read any other key's domains. -> { "name", "domains" }
  def current(browser_name)
    browser = browsers.find_by(name: browser_name) or raise Invalid, "No such gofer browser."
    browser.adapter.check["gofer_key"] || raise(Invalid, "gofer didn't say which key #{browser.name} is using.")
  rescue Browse::Error => e
    raise Invalid, "Couldn't read #{browser.name}'s current key from gofer: #{e.message}"
  end

  # -> the GoferKeyChange
  def change!(browser:, key_name:, domains:, unrestricted:, rationale:, by:)
    row = browsers.find_by(name: browser) or raise Invalid, "Pick a gofer browser."
    key_name = key_name.to_s.strip
    raise Invalid, "Enter the gofer key's name." if key_name.blank?

    list = parse_domains(domains, unrestricted: unrestricted)
    admin_token = ENV["GOFER_ADMIN_TOKEN"]
    raise Invalid, "GOFER_ADMIN_TOKEN is not set in hob's environment." if admin_token.blank?

    result = Browse::Backends::Gofer.new(row).update_key_domains(key_name, list, admin_token: admin_token, actor: by.name)
    last = GoferKeyChange.where(browser: row, key_name: key_name).recent.first
    GoferKeyChange.create!(browser: row, key_name: key_name, decider: by, domains_before: last&.domains_after,
                           domains_after: result["domains"], rationale: rationale.presence)
  rescue Browse::NotFound => e
    raise Invalid, "gofer: #{e.message}"
  rescue Browse::Invalid => e
    raise Invalid, "gofer rejected the domains: #{e.message}"
  rescue Browse::Forbidden => e
    raise Invalid, "gofer refused the admin credentials: #{e.message}"
  rescue Browse::Unavailable => e
    raise Invalid, e.message
  end

  # Domains, one per line, trimmed and lowercased like gofer's own
  # normalization (API.md). A blank line among typed domains is rejected
  # rather than silently dropped — it's more likely a stray keystroke
  # than intent. An empty list needs `unrestricted`, since that's what
  # clears a key's allowlist entirely (a meaningfully different,
  # security-relevant request, not just "nothing typed yet").
  def parse_domains(raw, unrestricted:)
    entries = raw.to_s.split("\n").map(&:strip)
    raise Invalid, "Remove the blank line among the domains." if entries.any?(&:blank?)
    raise Invalid, "Enter at least one domain, or check “unrestricted” to clear this key's allowlist." if entries.empty? && !unrestricted
    raise Invalid, "“unrestricted” is checked; clear the domains field too, or uncheck it." if entries.any? && unrestricted

    entries.map(&:downcase)
  end

  def describe(domains)
    domains.presence&.join(", ") || "unrestricted"
  end
end
