require "test_helper"

# SignIn: a sign-in returns to the host it began on, when that host is hob's.
class SignInTest < ActionDispatch::IntegrationTest
  setup do
    @env = ENV.to_h.slice("HOB_CLIENT_URL", "HOB_HOME_URL")
    ENV["HOB_CLIENT_URL"] = "https://hob.example"
    ENV["HOB_HOME_URL"] = "https://home.example/"
  end

  teardown do
    %w[HOB_CLIENT_URL HOB_HOME_URL].each { |key| @env.key?(key) ? ENV[key] = @env[key] : ENV.delete(key) }
    admin_signed_out!
  end

  test "the callback is on the home's host for a request there, and hob's for any other" do
    assert_equal "https://home.example/auth/oidc/callback", SignIn.callback("home.example")
    assert_equal "https://hob.example/auth/oidc/callback", SignIn.callback("hob.example")
    assert_equal "https://hob.example/auth/oidc/callback", SignIn.callback("evil.example")
    ENV.delete("HOB_HOME_URL")
    assert_equal "https://hob.example/auth/oidc/callback", SignIn.callback("home.example")
    ENV["HOB_HOME_URL"] = "https://hob.example"
    assert_not SignIn.home_host?("hob.example"), "a home on hob's own host has no host of its own"
  end

  test "each request sets up options of its own, so one sign-in's callback and prompt do not leak into the next" do
    shared = OmniAuth::Strategies::OpenIDConnect.new(->(_) { [ 404, {}, [] ] }, name: :oidc, setup: SignIn::SETUP,
                                                     client_options: { redirect_uri: "https://hob.example/auth/oidc/callback" })
    setup = lambda do |host, query|
      copy = shared.dup
      env = Rack::MockRequest.env_for("https://#{host}/auth/oidc?#{query}", method: "POST").merge("omniauth.strategy" => copy)
      copy.instance_variable_set(:@env, env)
      copy.setup_phase
      copy.options
    end

    home = setup.("home.example", "fresh=1")
    assert_equal [ "https://home.example/auth/oidc/callback", "login" ], [ home.client_options.redirect_uri, home[:prompt] ]
    hob = setup.("hob.example", "")
    assert_equal "https://hob.example/auth/oidc/callback", hob.client_options.redirect_uri
    assert_not_equal "login", hob[:prompt]
    assert_equal "https://hob.example/auth/oidc/callback", shared.options.client_options.redirect_uri
    assert_equal "https://home.example/auth/oidc/callback", home.client_options.redirect_uri
  end

  test "on the home's host the front door and a sign-in both lead home; on hob's they do not" do
    admin_signing_in!
    host! "home.example"
    get "/"
    assert_redirected_to "http://home.example/home"
    admin_sign_in
    assert_redirected_to "http://home.example/home"

    host! "hob.example"
    get "/"
    assert_response :not_found
    admin_sign_in
    assert_redirected_to "http://hob.example/admin"
  end
end
