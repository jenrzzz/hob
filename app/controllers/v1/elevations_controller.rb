module V1
  # The companion app proving its person is here now, for what a stolen key
  # must not do alone: purging, minting keys, unfreezing. The app opens
  # /app/sign_in?purpose=elevate, the person uses their passkey, and the code
  # that comes back raises the key that redeems it, and only that key, for
  # ApiKey::ELEVATION.
  #
  # POST /v1/elevation { code, code_verifier } → 201 { until }
  #
  # An action that needs it answers 403 with status: "elevation_required".
  class ElevationsController < ApplicationController
    before_action :require_trusted!
    rate_limit to: 20, within: 1.minute

    def create
      SignInGrant.elevate!(key: Current.api_key, code: params.require(:code), code_verifier: params[:code_verifier])
      Rails.logger.info("elevation: #{Current.principal.name}'s #{Current.surface} key until #{Current.api_key.elevated_until.utc.iso8601}")
      render json: { until: Current.api_key.elevated_until }, status: :created
    rescue SignInGrant::Invalid => e
      render json: { error: e.message }, status: :bad_request
    end
  end
end
