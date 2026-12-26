# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc,
  /\Apoints\z/, # a metric's readings, as POSTed to /v1/metrics/points: someone's weight, say
  /\A(spans|entry|place|front|hidden_apps|visits|hidden_sites)\z/, # what someone was doing and where, as sent to /v1/daybook and /v1/computers
  /\Afixes\z/, # where someone has been, as POSTed to /v1/locations
  /\Acards\z/, # someone's contacts, as POSTed to /v1/people/import
  /(\A|\.)config\.key\z/ # a todo backend's bearer key, as POSTed to /v1/todo_backends (TodoBackend)
]
