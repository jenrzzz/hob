module V1
  # A person's own daybook (DAYBOOK.md): what is turned on, their log with
  # its places, and their corrections. Whose is always whose key this is.
  # Agents read it with daybook.read, granted by name.
  #
  # GET    /v1/daybook?from=&to=       { person, settings, entries }
  # PATCH  /v1/daybook                 { presence?, log?, lastfm?, steam?, hidden_apps?, browsing?, hidden_sites? }
  # DELETE /v1/daybook?from=&to=       for good; after a fresh passkey
  # POST   /v1/daybook/spans           { person, kind, from, to, spans }
  # PATCH  /v1/daybook/entries/:id     { entry: { label?, activity?, from?, to? } }
  # DELETE /v1/daybook/entries/:id     take a line out
  # PATCH  /v1/daybook/places/:id      { place: { name?, home?, private?, radius? } }
  class DaybookController < ApplicationController
    wrap_parameters false

    before_action :require_trusted!
    before_action :require_elevated!, only: :destroy

    rescue_from(::Daybook::Invalid) { |e| render json: { error: e.message }, status: :unprocessable_entity }
    rescue_from(::Daybook::NotFound) { |e| render json: { error: e.message }, status: :not_found }

    def show = render(json: ::Daybook.own(Current.principal, from: params[:from], to: params[:to]))
    def update = render(json: ::Daybook.set(request.request_parameters, person: Current.principal, surface: Current.surface))
    def destroy = render(json: ::Daybook.delete(person: Current.principal, from: params[:from].presence, to: params[:to].presence))
    def report = render(json: ::Daybook.report(request.request_parameters, person: Current.principal, surface: Current.surface))
    def correct = render(json: ::Daybook.correct(params[:id], request.request_parameters["entry"], person: Current.principal))
    def remove = render(json: ::Daybook.remove(params[:id], person: Current.principal))

    def name_place
      render json: ::Daybook.name_place(params[:id], request.request_parameters["place"], person: Current.principal, surface: Current.surface)
    end
  end
end
