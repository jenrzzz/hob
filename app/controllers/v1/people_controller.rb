module V1
  # Who the household knows (PEOPLE.md), for a person to read on their phone.
  # Changes go through agents and the sentinel, as on the admin page, but for
  # the contacts a person sends from their own phone (People::Cards).
  #
  # GET  /v1/people?q=      everyone, by name, and the realms this key may add to
  # GET  /v1/people/loops   what is open, longest-waiting first
  # GET  /v1/people/:id     the brief an agent would read
  # POST /v1/people/import  { cards: [{ name, handles, … }], realm }
  class PeopleController < ApplicationController
    # The body goes to People as it came, and an unknown field is refused there.
    wrap_parameters false

    before_action :require_trusted!

    rescue_from(::People::Invalid) { |e| render json: { error: e.message }, status: :unprocessable_entity }
    rescue_from(::People::NotFound) { render json: { error: "not found" }, status: :not_found }

    def index
      render json: ::People.list({ "q" => params[:q].presence, "limit" => 200 }.compact)
                             .merge(realms: Realm.where(rank: ..clearance_rank).order(:rank).pluck(:slug))
    end

    def loops
      render json: ::People.loops("limit" => 100)
    end

    def show
      render json: ::People.get("person" => params[:id], "events" => 50)
    end

    def import
      by = ::People::Writer.new(principal: Current.principal, surface: Current.surface)
      render json: ::People::Cards.import(request.request_parameters, by: by)
    end
  end
end
