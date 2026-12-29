# The household's page in a browser (HOME.md): a `browser` display, for a
# signed-in person. The page is hob's own, so unlike a screen's browser view
# (DisplayLiveController) it can be acted on: a todo ticked off, a post taken
# down, a held request decided, each as the person, at their own clearance.
#
#   GET  /home                         the person's home (or the first there is)
#   GET  /home/:name                   one home
#   GET  /home/:name/panels            its panels alone, which an open page asks for every Home::POLL seconds
#   GET  /home/:name/sealed/:key       an agent's HTML, for a sandboxed frame
#   POST /home/:name/todos/complete    { id }
#   POST /home/:name/posts/:id/clear
#   POST /home/:name/requests/:id/decide   { decision: allow | deny }
#
# What the page shows is read at the display's realm or below, whoever is
# signed in (Home.panels); what a person does from it they do as themselves.
#
# Nothing an agent wrote runs here. The page's policy runs one script, hob's,
# by nonce; it loads no pictures but data: ones, so scrubbed Markdown cannot
# fetch; and it frames only itself and the hosts Home.frame_hosts names.
class HomeController < Admin::BaseController
  layout "home"

  # An agent's HTML: its own origin, its own inline scripts and styles, and
  # nothing from the network (ARTIFACTS.md, "An agent's page is an agent's program").
  SEALED_POLICY = "sandbox allow-scripts; default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; " \
                  "img-src data: blob:; font-src data:; media-src data: blob:; form-action 'none'; base-uri 'none'".freeze

  before_action :find_home, except: :index
  rescue_from(Home::NotFound, ActiveRecord::RecordNotFound) { render plain: "Not found", status: :not_found }

  def index
    home = Home.default_for(current_person)
    return redirect_to home_path(home.name) if home

    policy!
    render :none
  end

  def show
    @homes = Home.homes.to_a
    @panels = Home.panels(@display, now: now)
    policy!
  end

  def panels
    @panels = Home.panels(@display, now: now)
    response.headers["Cache-Control"] = "no-store"
    render partial: "home/panels", locals: { panels: @panels, display: @display }
  end

  def sealed
    document = Home.sealed(@display, params[:key]) or raise Home::NotFound
    response.headers["Content-Security-Policy"] = SEALED_POLICY
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Cache-Control"] = "private, no-store"
    send_data document, type: "text/html; charset=utf-8", disposition: "inline"
  end

  def complete_todo
    Todos.complete(params.expect(:id))
    Home::Live.completed(params[:id])
    render json: { ok: true }
  rescue Todos::Error, ActionController::ParameterMissing => e
    render json: { ok: false, message: e.message }, status: :unprocessable_content
  end

  def clear_post
    @display.posts.live.find(params[:id]).clear!
    render json: { ok: true }
  end

  def decide
    row = ::Sentinel.decide!(SentinelRequest.find(params[:id]), decision: params.expect(:decision), decider: current_person)
    render json: { ok: true, message: "#{row.capability.name} for #{row.principal.name}: #{row.status}." }
  rescue Gateway::Invalid, ActionController::ParameterMissing => e
    render json: { ok: false, message: e.message }, status: :unprocessable_content
  end

  private

  def find_home
    @display = Home.find!(params[:name])
  end

  def now
    @now ||= Time.current
  end

  def policy!
    @nonce = SecureRandom.base64(18)
    frames = ([ "'self'" ] + Home.frame_hosts.map { |host| "https://#{host}" }).join(" ")
    response.headers["Content-Security-Policy"] =
      "default-src 'none'; script-src 'nonce-#{@nonce}'; style-src 'unsafe-inline'; img-src data:; connect-src 'self'; " \
      "frame-src #{frames}; form-action 'self'; base-uri 'none'; frame-ancestors 'none'"
    response.headers["Referrer-Policy"] = "no-referrer"
    response.headers["Cache-Control"] = "no-store"
  end
end
