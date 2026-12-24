module V1
  # A slip (Slip; MEMORY.md, "A slip"): a dose a persona did not take, given
  # by a person and never shown to her. A person's key only: an agent has no
  # route here, and a surface's or worker's key is refused.
  #
  #   GET    /v1/personas/:key/slip   the one she is under, with her sheet as the altered her reads it
  #                                   at this clearance, and the ones that ended; { slip: null } on none
  #   POST   /v1/personas/:key/slip   { level: low|medium|high, minutes?: 10..360, flicker?: true,
  #                                     realm?, ops: [{ op: add|set|replace|remove, section, entry?, text? }] }
  #                                   gives one, ending any that is running
  #   DELETE /v1/personas/:key/slip   ends it now; what she wrote under it stays
  class PersonaSlipsController < ApplicationController
    before_action :require_trusted!
    before_action { @persona = Persona.find_by!(key: params[:persona_key]) }

    def show
      render json: shown(Slip.of(@persona))
    end

    def create
      ops = Array(params[:ops]).map { |op| op.respond_to?(:permit) ? op.permit(:op, :section, :entry, :text).to_h : op.to_h }
      slip = Slip.give!(@persona, by: Current.principal, level: params.require(:level), minutes: params[:minutes],
                                  ops: ops, realm: params[:realm], flicker: params[:flicker] != false && params[:flicker] != "false")
      render json: shown(slip), status: :created
    end

    def destroy
      Slip.end!(@persona)
      render json: shown(nil)
    end

    private

    def shown(slip)
      { slip: slip&.as_json(persona: @persona), past: Array(@persona.reload.slip.to_h["past"]) }
    end
  end
end
