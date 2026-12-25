module V1
  # Who the household knows (PEOPLE.md), for a person to read on their phone.
  # Changes go through agents and the sentinel, as on the admin page.
  #
  # GET /v1/people?q=      everyone, by name
  # GET /v1/people/loops   what is open, longest-waiting first
  # GET /v1/people/:id     the brief an agent would read
  class PeopleController < ApplicationController
    before_action :require_trusted!

    rescue_from(::People::Invalid) { |e| render json: { error: e.message }, status: :unprocessable_entity }
    rescue_from(::People::NotFound) { render json: { error: "not found" }, status: :not_found }

    def index
      render json: ::People.list({ "q" => params[:q].presence, "limit" => 200 }.compact)
    end

    def loops
      render json: ::People.loops("limit" => 100)
    end

    def show
      render json: ::People.get("person" => params[:id], "events" => 50)
    end
  end
end
