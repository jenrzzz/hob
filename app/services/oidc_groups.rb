# The groups sign-in clients are limited to (OIDC.md): make one, and say who
# is in it. What an app lets in is decided by its client (OidcClients); this
# is who that means.
#
# Groups that let people into hob itself are out of reach: being in one is
# being able to approve anything here, so who is in it is decided at the
# provider, by hand. If hob can't tell which those are, it changes nothing.
# Nothing here makes, changes, or deletes a person, or deletes a group.
class OidcGroups
  Error = OidcClients::Error

  NAME = /\A[a-z0-9][a-z0-9-]{1,62}\z/
  # The account Pocket ID's static API key acts as: hob's own, not a person.
  API_USER = "00000000-0000-0000-0000-000000000000".freeze

  def initialize(provider: nil, own: ENV["HOB_OIDC_CLIENT_ID"])
    @provider = provider
    @own = own.presence
  end

  # Every group with who is in it and what it lets them into, and everyone
  # there is to add.
  def list
    clients = provider.clients
    { groups: provider.groups.map { |group| summary(group["id"], clients) }.sort_by { |g| g[:name] },
      people: people.map { |person| { username: person["username"], name: person["displayName"], disabled: person["disabled"] } } }
  end

  def create(name:, label: nil, members: nil)
    raise Error, "group must be 2 to 63 of a-z, 0-9, and dash" unless NAME.match?(name.to_s)
    raise Error, "a group #{name} already exists; to change who is in it, ask for oidc.group.change" if find(name)

    ids = ids!(members)
    group = provider.create_group("name" => name, "friendlyName" => label.presence || name.tr("-", " ").capitalize)
    provider.set_members(group.fetch("id"), ids) if ids.any?
    { group: summary(group["id"]) }
  end

  # Adds and takes out by name, against who is in it when this runs, so what
  # was approved is what changes.
  def change(name:, add: nil, remove: nil)
    raise Error, "say who to add or remove" if add.blank? && remove.blank?

    both = Array(add) & Array(remove)
    raise Error, "#{both.join(', ')} can't be both added and removed" if both.any?

    group = find(name) or raise Error, "there is no group #{name} (there is: #{provider.groups.map { |g| g["name"] }.sort.join(', ')})"
    raise Error, "#{name} lets people into hob itself: change who is in it at the provider, by hand" if hobs_own.include?(group["id"])

    adding, removing = ids!(add), ids!(remove)
    before = members(group["id"]).map { |person| person["id"] }
    after = (before | adding) - removing
    provider.set_members(group["id"], after) if after.to_set != before.to_set
    { group: summary(group["id"]), added: (after - before).size, removed: (before - after).size }
  end

  private

  def find(name) = provider.groups.find { |group| group["name"] == name }
  def members(id) = Array((provider.group(id) or raise Error, "that group is gone")["users"])
  def people = provider.users.reject { |person| person["id"] == API_USER }.sort_by { |person| person["username"] }

  def hobs_own
    client = @own && provider.client(@own)
    raise Error, "hob can't tell which groups let people into itself (HOB_OIDC_CLIENT_ID), so it changes none" unless client

    Array(client["allowedUserGroups"]).map { |group| group["id"] }
  end

  def ids!(usernames)
    return [] if usernames.blank?

    known = people.to_h { |person| [ person["username"], person["id"] ] }
    unknown = usernames - known.keys
    raise Error, "no account #{unknown.join(', ')} at the provider (there is: #{known.keys.join(', ')})" if unknown.any?

    known.values_at(*usernames.uniq)
  end

  def summary(id, clients = provider.clients)
    group = provider.group(id) or raise Error, "that group is gone"
    apps = clients.select { |client| client["isGroupRestricted"] && Array(client["allowedUserGroups"]).any? { |g| g["id"] == id } }
    { name: group["name"], label: group["friendlyName"], members: Array(group["users"]).map { |person| person["username"] }.sort,
      lets_into: apps.map { |client| client["name"] }.sort, hobs_own: apps.any? { |client| client["id"] == @own } }
  end

  def provider
    @provider ||= OidcClients::PocketId.from_env
  end
end
