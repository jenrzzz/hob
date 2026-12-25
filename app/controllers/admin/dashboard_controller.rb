module Admin
  # hob at a glance (Dashboard). Every number links to the page (or names the
  # rake task) that acts on it; this page only shows.
  class DashboardController < BaseController
    def index
      @now = Time.current
      Dashboard.new(person: current_person, surface: "admin", now: @now).read.each { |name, value| instance_variable_set(:"@#{name}", value) }
    end
  end
end
