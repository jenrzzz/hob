module V1
  # Who the household knows (PEOPLE.md), for a person to read on their phone.
  # Changes go through agents and the sentinel, as on the admin page, but for
  # the contacts a person sends from their own phone (People::Cards) and what
  # they say of an open loop. An agent needs a person to dismiss one; here the
  # person is who is asking.
  #
  # GET  /v1/people?q=      everyone, by name, and the realms this key may add to
  # GET  /v1/people/loops   what is open, longest-waiting first
  # GET  /v1/people/:id     the brief an agent would read
  # POST /v1/people/import  { cards: [{ name, handles, … }], realm }
  #
  # PATCH /v1/people/loops/:id           { summary?, kind?, until? }, until null to wake it now
  # POST  /v1/people/loops/:id/settle    { how, note? }, how it was settled (People::SETTLED)
  # POST  /v1/people/loops/:id/dismiss   { reason, never_again? }, never a loop at all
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
      render json: ::People::Cards.import(request.request_parameters, by: writer)
    end

    def revise = render(json: ::People.revise(about_loop, by: writer))
    def settle = render(json: ::People.settle(about_loop, by: writer))
    def dismiss = render(json: ::People.dismiss(about_loop, by: writer))

    private

    def about_loop = request.request_parameters.merge("loop" => params[:id])
    def writer = ::People::Writer.new(principal: Current.principal, surface: Current.surface)
  end
end
