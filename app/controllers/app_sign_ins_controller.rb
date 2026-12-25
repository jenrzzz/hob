# The companion app's sign-in, in the browser sheet it opens
# (ASWebAuthenticationSession): the person signs in as for /admin, confirms,
# and hob redirects to hob://signed-in with a one-time code (SignInGrant) the
# app trades for a key at POST /v1/app_sessions.
#
#   GET /app/sign_in?redirect_uri=hob://signed-in&state=…&code_challenge=…
#                    &code_challenge_method=S256&device=Jenner's%20iPhone
#
# With purpose=elevate the same page raises a key the app already has, for
# ten minutes (POST /v1/elevation). Being signed in is not enough for that:
# the provider must say the passkey was used within FRESH, and one use of it
# is good for one code.
class AppSignInsController < Admin::BaseController
  REDIRECT_URI = "hob://signed-in"

  FRESH = 2.minutes
  PARAMS = %i[redirect_uri state code_challenge code_challenge_method device purpose].freeze

  # Before require_person!, so signing in for this is already the fresh kind.
  prepend_before_action :require_fresh_passkey!, if: :elevating?
  before_action :validate!
  helper_method :elevating?

  def new
    @surface = surface
  end

  def create
    return redirect_back_to_app(error: "access_denied") if params[:cancel].present?

    code = SignInGrant.issue!(principal: current_person, code_challenge: params[:code_challenge], surface: surface,
                              purpose: elevating? ? "elevate" : "sign_in")
    session.delete(:authenticated_at) if elevating?
    Rails.logger.info("app sign-in: #{current_person.name} #{elevating? ? 'raised' : 'signed in'} #{surface}")
    redirect_back_to_app(code: code)
  end

  private

  def elevating? = params[:purpose] == "elevate"

  def require_fresh_passkey!
    at = session[:authenticated_at].to_i
    came_from_passkey = session.delete(:came_fresh)
    return if at.positive? && Time.at(at) > FRESH.ago
    # Came straight back from the provider, and it did not say when the
    # passkey was used: asking again would only go round.
    if came_from_passkey
      @problem = "The sign-in provider did not confirm a passkey just now"
      return render(:invalid, status: :forbidden)
    end

    session[:asked_fresh] = true
    session[:return_to] = app_sign_in_path(params.permit(*PARAMS).to_h)
    redirect_to login_path(fresh: 1)
  end

  # Everything the app sent must be exactly what we expect; the redirect
  # target above all, since the code travels in it.
  def validate!
    problem =
      if params[:redirect_uri] != REDIRECT_URI then "redirect_uri must be #{REDIRECT_URI}"
      elsif params[:code_challenge_method] != "S256" then "code_challenge_method must be S256"
      elsif !params[:code_challenge].to_s.match?(SignInGrant::CHALLENGE_FORMAT) then "code_challenge is malformed"
      elsif params[:state].blank? || params[:state].to_s.length > 200 then "state is missing"
      end
    return if problem.nil?

    @problem = problem
    render :invalid, status: :bad_request
  end

  def surface
    device = params[:device].to_s.squish.presence || "phone"
    "app:#{device.truncate(40, omission: '')}"
  end

  def redirect_back_to_app(**query)
    redirect_to "#{REDIRECT_URI}?#{query.merge(state: params[:state]).to_query}", allow_other_host: true
  end
end
