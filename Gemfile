source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4"
# Use postgresql as the database for Active Record
gem "pg", "~> 1.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Use the database-backed adapters for Rails.cache and Active Job
gem "solid_cache"
gem "solid_queue"
gem "fugit", "~> 1.11" # cron lines for schedules (SCHEDULES.md); solid_queue already depends on it

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# shell.* (SHELL.md): commands on a machine over ssh. ed25519 and bcrypt_pbkdf
# are what net-ssh needs to read an ed25519 key.
gem "net-ssh"
gem "ed25519"
gem "bcrypt_pbkdf"

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
gem "kamal", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Rack CORS for handling Cross-Origin Resource Sharing (CORS), making cross-origin Ajax possible
gem "rack-cors"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false
end

# Provider abstraction under the gateway plane (same layer mise uses)
# Pinned to the release candidate: 1.x has CVE-2026-67991 and no fixed 1.x release. Loosen to "~> 2.0" once 2.0 is out.
gem "ruby_llm", "2.0.0"

gem "apnotic", "~> 1.8"

# Error reporting; config/initializers/sentry.rb, on only where SENTRY_DSN is set
gem "sentry-ruby"
gem "sentry-rails"

gem "omniauth", "~> 2.1"
gem "omniauth_openid_connect", "~> 0.8.0"
gem "omniauth-rails_csrf_protection", "~> 2.0"

gem "json_schemer", "~> 2.5"

gem "icalendar", "~> 2.12"

gem "rrule", "~> 0.8"

# Markdown for display posts and readers' EPUBs (DISPLAY.md)
gem "kramdown", "~> 2.5"
