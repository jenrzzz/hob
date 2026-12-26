module V1
  # The computers a person has asked to report what they use on them
  # (DAYBOOK.md, "Computers"). A person adds and removes them with their key;
  # the computer has a one-time code, and then a token good only for `report` and `browsing`.
  #
  # POST   /v1/computers          → 201 { code, expires_at }
  # DELETE /v1/computers/:id
  # POST   /v1/computers/pair     { code, name, platform } → 201 { token, name }
  # POST   /v1/computers/report   { from, to, spans: [{ activity, from, to }], front } → { wanted, hidden, browsing }
  # POST   /v1/computers/browsing { browser, from, to, visits: [{ site, at }] } → { kept }
  class ComputersController < ApplicationController
    BY_COMPUTER = %i[pair report browsing].freeze

    wrap_parameters false

    skip_before_action :authenticate!, :gate_agents!, only: BY_COMPUTER
    skip_around_action :with_clearance, only: BY_COMPUTER
    before_action :require_trusted!, except: BY_COMPUTER
    rate_limit to: 10, within: 1.minute, only: :pair

    rescue_from(::Daybook::Invalid) { |e| render json: { error: e.message }, status: :unprocessable_entity }
    rescue_from(::Daybook::NotFound) { |e| render json: { error: e.message }, status: :not_found }

    def create = render(json: ::Daybook::Computers.invite(Current.principal), status: :created)
    def destroy = render(json: ::Daybook::Computers.forget(params[:id], person: Current.principal, surface: Current.surface))
    def pair = render(json: ::Daybook::Computers.pair(request.request_parameters), status: :created)

    def report = reporting { |computer| ::Daybook::Computers.report(request.request_parameters, computer: computer) }
    def browsing = reporting { |computer| ::Daybook::Browsing.report(request.request_parameters, computer: computer) }

    private

    # At full clearance, as the daybook's jobs are: what it answers holds none of the log.
    def reporting
      computer = Computer.authenticate(request.authorization.to_s.delete_prefix("Bearer "))
      return render json: { error: "unauthorized" }, status: :unauthorized unless computer&.principal&.trusted?

      Clearance.with("intimate") do
        Current.set(surface: computer.surface) { render json: yield(computer) }
      end
    end
  end
end
