module V1
  # GET /v1/dashboard: the admin home page's numbers (Dashboard), for the
  # companion app. People only.
  class DashboardController < ApplicationController
    before_action :require_trusted!

    def show
      render json: Dashboard.new(person: Current.principal, surface: Current.surface).as_json
    end
  end
end
