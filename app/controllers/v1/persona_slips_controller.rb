module V1
  # A slip (Slip; MEMORY.md, "A slip"): a dose a persona did not take, given
  # by a person and never shown to her. A person's key only: an agent has no
  # route here, and a surface's or worker's key is refused.
  #
  #   GET    /v1/personas/:key/slip   the one she is under, with her sheet as the altered her reads it
  #                                   at this clearance, and the ones that ended; { slip: null } on none
  #   POST   /v1/personas/:key/slip   { level: low|medium|high, minutes?: 10..360, flicker?: true,
  #                                     realm?, ops: [{ op: add|set|replace|remove, section, entry?, text? }],
  #                                     voice?: how the altered her talks, in her own words }
  #                                   gives one, ending any that is running
  #                                   or { recipe: name, level?, minutes? }: one from the shelf, as written
  #                                   or turned up or down for this once
  #   DELETE /v1/personas/:key/slip   ends it now; what she wrote under it stays
  #
  # The shelf (Slip::Shelf): slips written down to give again. Every answer
  # here carries it (`shelf`), as far as this clearance may read, and
  # `writer`: the model the altered her is written by when it is not her own
  # (Slip.writer), else null.
  #
  #   PUT    /v1/personas/:key/slip/shelf   { name, level, minutes?, flicker?, realm?, ops, voice? } writes one down,
  #                                         over any of that name; nothing is given
  #   DELETE /v1/personas/:key/slip/shelf/:name   forgets one
  class PersonaSlipsController < ApplicationController
    before_action :require_trusted!
    before_action { @persona = Persona.find_by!(key: params[:persona_key]) }

    def show
      render json: shown(Slip.of(@persona))
    end

    def create
      slip = Slip.give!(@persona, by: Current.principal, **given)
      render json: shown(slip), status: :created
    end

    def keep
      Slip::Shelf.keep!(@persona, by: Current.principal, name: params.require(:name), **written)
      render json: shown(Slip.of(@persona))
    end

    def forget
      Slip::Shelf.drop!(@persona, params.require(:name)) or raise ActiveRecord::RecordNotFound
      render json: shown(Slip.of(@persona))
    end

    def destroy
      Slip.end!(@persona)
      render json: shown(nil)
    end

    private

    # What the request gives: a slip written out, or a recipe off the shelf
    # with whatever of it this giving turns up or down.
    def given
      return written if params[:recipe].blank?

      recipe = Slip::Shelf.find(@persona, params[:recipe]) or raise ActiveRecord::RecordNotFound
      { level: params[:level].presence || recipe["level"], minutes: params[:minutes].presence || recipe["minutes"],
        ops: recipe["ops"], realm: recipe["realm"], flicker: recipe["flicker"], name: recipe["name"],
        voice: recipe["voice"] }
    end

    def written
      ops = Array(params[:ops]).map { |op| op.respond_to?(:permit) ? op.permit(:op, :section, :entry, :text).to_h : op.to_h }
      { level: params.require(:level), minutes: params[:minutes], ops: ops, realm: params[:realm],
        flicker: params[:flicker] != false && params[:flicker] != "false", voice: params[:voice] }
    end

    def shown(slip)
      { slip: slip&.as_json(persona: @persona), past: Array(@persona.reload.slip.to_h["past"]),
        shelf: Slip::Shelf.of(@persona), writer: Slip.writer_model(@persona) }
    end
  end
end
