# Which address a sign-in comes back to (config/initializers/omniauth.rb).
# hob answers at HOB_CLIENT_URL, and the household's page in a browser may
# have a host of its own (HOB_HOME_URL, HOME.md). A session's cookie belongs
# to the host that set it, so a sign-in begun on one host must return to that
# host: the provider's callback is the host the person asked on, when it is
# one of hob's, and HOB_CLIENT_URL otherwise. The provider must list each
# callback too (Pocket ID: the client's callback URLs).
module SignIn
  module_function

  def base
    (ENV["HOB_CLIENT_URL"].presence || "http://localhost:3400").chomp("/")
  end

  def home_base
    ENV["HOB_HOME_URL"].presence&.chomp("/")
  end

  # The home's own host, when it has one that is not hob's.
  def home_host
    host = host_of(home_base)
    host unless host == host_of(base)
  end

  def home_host?(host)
    home_host.present? && host == home_host
  end

  # Where the provider sends a person who asked on `host`.
  def callback(host)
    "#{home_host?(host) ? home_base : base}/auth/oidc/callback"
  end

  def host_of(url)
    url && URI(url).host
  rescue URI::InvalidURIError
    nil
  end

  # OmniAuth's setup phase. A strategy is copied for each request but its
  # options are not, so what one request set the next would inherit: the
  # copy gets options of its own first.
  SETUP = lambda do |env|
    strategy = env["omniauth.strategy"]
    strategy.instance_variable_set(:@options, strategy.options.dup)
    request = Rack::Request.new(env)
    strategy.options.client_options.redirect_uri = callback(request.host)
    # Asked for a fresh passkey (AppSignInsController): not the provider's own session.
    strategy.options[:prompt] = "login" if request.params["fresh"].present?
  end
end
