module V1
  # Where a person has been (LOCATIONS.md), from their own phone and for no
  # one else: whose is always whose key this is, and nothing here takes a name.
  #
  # GET    /v1/locations?from=&to=   their fixes in a stretch of time, and how many are kept
  # POST   /v1/locations             { person, fixes: [...] }
  # DELETE /v1/locations?from=&to=   for good, all of them if no times are given; after a fresh passkey
  class LocationsController < ApplicationController
    # The body goes to Locations as it came, and an unknown field is refused there.
    wrap_parameters false

    before_action :require_trusted!
    before_action :require_elevated!, only: :destroy

    rescue_from(::Locations::Invalid) { |e| render json: { error: e.message }, status: :unprocessable_entity }

    def index
      render json: ::Locations.read(person: Current.principal, **span)
    end

    def create
      render json: ::Locations.record(request.request_parameters, person: Current.principal, surface: Current.surface)
    end

    def destroy
      render json: ::Locations.delete(person: Current.principal, **span)
    end

    private

    def span = { from: params[:from].presence, to: params[:to].presence }
  end
end
