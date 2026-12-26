# The household's sign-in clients (OIDC.md): register an app with the OIDC
# provider (Pocket ID) and hand the client straight to the app's environment
# on Coolify, so its secret is never shown to a person or an agent. The same
# idea as Provision, which does this for hob's own keys.
#
# What keeps it narrow, since the provider's key can do anything there:
#
#   - hob's own client is out of reach. /admin signs in through it, so a bad
#     edit would lock out the person who could undo it.
#   - A client is limited to groups that already exist. Making them and
#     saying who is in them is asked for, and approved, apart (OidcGroups).
#   - Who may sign in is always said: `groups`, or `everyone: true`.
#   - Changing a client that exists takes `update: true`, so a request that
#     reads as "a new app" can't quietly change an old one.
class OidcClients
  class Error < StandardError; end

  CLIENT_ID = /\A[a-z0-9][a-z0-9._-]{1,127}\z/
  ENV_PREFIX = /\A[A-Z][A-Z0-9_]{1,60}\z/
  LOCAL_HOSTS = %w[localhost 127.0.0.1].freeze

  # What an update must send back unchanged: the provider replaces the whole
  # client, and reads a field left out as false or empty.
  KEPT = %w[name notes disabled callbackURLs logoutCallbackURLs backchannelLogoutURL isPublic pkceEnabled requiresReauthentication
            requiresPushedAuthorizationRequests skipConsent credentials launchURL isGroupRestricted
            accessTokenDurationMinutes refreshTokenDurationMinutes deviceCodeEnabled tokenSigningAlg claimMappingPolicyId].freeze

  def initialize(provider: nil, coolify: nil, issuer: ENV["HOB_OIDC_ISSUER"], own: ENV["HOB_OIDC_CLIENT_ID"])
    @provider = provider
    @coolify = coolify
    @issuer = issuer.presence
    @own = own.presence
  end

  # Every client, and the groups one can be limited to. Never a secret.
  def list
    { clients: provider.clients.map { |client| summary(client) }.sort_by { |c| c[:id] },
      groups: provider.groups.map { |group| { name: group["name"], label: group["friendlyName"], people: group["userCount"] } } }
  end

  # Create a client (or, with update, change one) and give it to its app as
  # <env_prefix>_ISSUER, _CLIENT_ID, and _CLIENT_SECRET, then restart the app.
  # Everything is checked before anything is written. If it fails part way,
  # asking again with update: true finishes the job: an app holding no secret
  # is given one.
  def provision(id:, app:, env_prefix:, name: nil, callbacks: nil, groups: nil, everyone: nil, update: false)
    check!(id, env_prefix)
    callbacks = callbacks!(callbacks) unless callbacks.nil?
    existing = provider.client(id)
    access = access!(groups, everyone, required: existing.nil?)
    guard_existing!(id, existing, update)
    raise Error, "callbacks is required for a new client" if existing.nil? && callbacks.nil?

    uuid = app_uuid!(app)
    held = coolify.env(uuid)
    # A secret beside another client's id is that client's.
    holds_secret = held.key?("#{env_prefix}_CLIENT_SECRET") && !others?(held, env_prefix, id)
    write(id, existing, name: name, callbacks: callbacks, access: access)
    mint = existing.nil? || !holds_secret || provider.secrets(id).empty?
    env = hand_over(id, uuid, env_prefix, mint: mint)
    { client: summary(provider.client(id)), created: existing.nil?, app: app, env: env, new_secret: mint, restarted: true }
  end

  # A new secret for a client that exists. The app is given it before the
  # older ones are deleted, so it is never left holding a dead one.
  def rotate(id:, app:, env_prefix:)
    check!(id, env_prefix)
    existing = provider.client(id) or raise Error, "there is no client #{id}"
    refuse_public!(id, existing)
    uuid = app_uuid!(app)
    keys = %w[CLIENT_ID CLIENT_SECRET].map { |suffix| "#{env_prefix}_#{suffix}" }
    held = coolify.env(uuid)
    missing = keys - held.keys
    raise Error, "#{app} has no #{missing.join(' or ')}: nothing there to rotate" if missing.any?
    raise Error, "#{app} signs in with another client under #{env_prefix}, not #{id}" if others?(held, env_prefix, id)

    older = provider.secrets(id).map { |secret| secret["id"] }
    env = hand_over(id, uuid, env_prefix, mint: true)
    older.each { |secret| provider.delete_secret(id, secret) }
    { client: id, app: app, env: env, deleted_secrets: older.size, restarted: true }
  end

  private

  def check!(id, env_prefix)
    raise Error, "HOB_OIDC_ISSUER is not set (the issuer apps are told to use)" unless @issuer
    raise Error, "client must be 2 to 128 of a-z, 0-9, dot, dash, and underscore" unless CLIENT_ID.match?(id.to_s)
    raise Error, "#{id} is hob's own sign-in: change it at the provider, by hand" if id == @own || id == "hob"
    raise Error, "env_prefix must be capitals, digits, and underscores, e.g. PARLOUR_OIDC" unless ENV_PREFIX.match?(env_prefix.to_s)
    raise Error, "env_prefix may not start with HOB_: those are hob's own settings" if env_prefix.start_with?("HOB_")
  end

  def guard_existing!(id, existing, update)
    if existing && !update
      raise Error, "a client #{id} already exists; to change it, ask again with update: true"
    elsif existing.nil? && update
      raise Error, "there is no client #{id} to update"
    end
    refuse_public!(id, existing) if existing
  end

  def refuse_public!(id, client)
    raise Error, "#{id} is a public client, which has no secret to hand over" if client["isPublic"]
  end

  # Exact addresses only: a wildcard callback lets whoever holds a matching
  # one collect sign-ins.
  def callbacks!(callbacks)
    raise Error, "callbacks must list at least one URL" unless callbacks.is_a?(Array) && callbacks.any?

    callbacks.each do |callback|
      uri = begin
        URI.parse(callback.to_s)
      rescue URI::InvalidURIError
        nil
      end
      secure = uri.is_a?(URI::HTTPS) || (uri.is_a?(URI::HTTP) && LOCAL_HOSTS.include?(uri.host))
      ok = secure && uri.host.present? && uri.userinfo.nil? && uri.fragment.nil? && callback.exclude?("*")
      raise Error, "#{callback.inspect} is not an exact https URL (http is for localhost only)" unless ok
    end
  end

  # -> nil (leave it as it is), :everyone, or the groups' ids.
  def access!(groups, everyone, required:)
    raise Error, "say groups or everyone: true, not both" if everyone && groups.present?
    return :everyone if everyone == true

    if groups.blank?
      raise Error, "say who may sign in: groups, or everyone: true" if required || !groups.nil?

      return nil
    end

    known = provider.groups.to_h { |group| [ group["name"], group["id"] ] }
    unknown = groups - known.keys
    raise Error, "no group #{unknown.join(', ')} at the provider (there is: #{known.keys.sort.join(', ')})" if unknown.any?

    known.values_at(*groups.uniq)
  end

  # By name, never uuid: the name is what the person approving reads.
  def app_uuid!(app)
    found = coolify.applications.select { |candidate| candidate["name"] == app }
    raise Error, "no Coolify app is named #{app.inspect}" if found.empty?
    raise Error, "#{found.size} Coolify apps are named #{app.inspect}" if found.size > 1

    found.first["uuid"]
  end

  def others?(held, prefix, id)
    held["#{prefix}_CLIENT_ID"].present? && held["#{prefix}_CLIENT_ID"] != id
  end

  # Restricted first, groups second: between the two nobody can sign in,
  # rather than everybody.
  def write(id, existing, name:, callbacks:, access:)
    fields = existing ? existing.slice(*KEPT) : { "name" => id, "isPublic" => false }
    fields["pkceEnabled"] = true if existing.nil?
    fields["name"] = name if name.present?
    fields["callbackURLs"] = callbacks if callbacks
    fields["isGroupRestricted"] = access != :everyone if access

    existing ? provider.update(id, fields) : create(id, fields)
    provider.set_groups(id, access) if access.is_a?(Array)
  end

  # The provider gives a new client a secret of its own. Nobody is told it, so
  # it doesn't stay live beside the one the app is given.
  def create(id, fields)
    provider.create(fields.merge("id" => id))
    provider.secrets(id).each { |secret| provider.delete_secret(id, secret["id"]) }
  end

  def hand_over(id, uuid, prefix, mint:)
    secret = provider.create_secret(id) if mint
    env = { "#{prefix}_ISSUER" => @issuer, "#{prefix}_CLIENT_ID" => id }
    env["#{prefix}_CLIENT_SECRET"] = secret.fetch("secret") if secret
    begin
      coolify.set_env(uuid, env, secret: "#{prefix}_CLIENT_SECRET")
    rescue StandardError
      provider.delete_secret(id, secret["id"]) if secret # nobody holds it; don't leave it live
      raise
    end
    coolify.restart(uuid)
    env.keys
  end

  def summary(client)
    groups = Array(client["allowedUserGroups"]).map { |group| group["name"] }
    { id: client["id"], name: client["name"], callbacks: Array(client["callbackURLs"]), public: client["isPublic"], pkce: client["pkceEnabled"],
      who: client["isGroupRestricted"] ? groups : "everyone", secrets: Array(client.dig("credentials", "secrets")).size,
      hobs_own: client["id"] == @own }
  end

  def provider
    @provider ||= PocketId.from_env
  end

  def coolify
    @coolify ||= Provision::Coolify.from_env
  end
end
