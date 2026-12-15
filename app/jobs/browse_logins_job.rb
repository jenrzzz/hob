# Whether the household's browsers are still signed into the sites people
# logged them into (BROWSE.md, "Logins"), from config/recurring.yml: twice a
# day, before the curator's refreshes, so an expired login is news before a
# story is missed. Full clearance: every browser, at every realm.
class BrowseLoginsJob < ApplicationJob
  queue_as :default

  def perform
    Clearance.with("intimate") do
      Current.set(surface: Browse::Logins::SURFACE) { Browse::Logins.sweep! }
    end
  end
end
