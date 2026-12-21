# A backend row names the env var that holds its secret (`key_env`, a feed's
# `url_env`); the value lives in each app's own environment. hob and hob-jobs
# are two apps, so a secret set on one can be missing from the other, and the
# backend is then "unavailable" only where nobody is looking. This asks, in
# the process it runs in, which enabled rows name a variable that isn't set.
#
# config/initializers/solid_queue.rb runs it as bin/jobs starts. Providers
# are left out: one with no key is a normal state (Provider#available?).
module MissingSecrets
  class Missing < StandardError; end

  SOURCES = %w[Browser BudgetBackend CalendarBackend Console MailBackend NoteBackend ShellHost TextBackend TodoBackend].freeze

  module_function

  # { "FASTMAIL_APP_PASSWORD" => ["CalendarBackend jenner-fastmail"], ... }
  # Every realm's rows, whatever the caller's clearance: for hob's own
  # processes, not for answering a request.
  def find
    Clearance.with(Realm.order(rank: :desc).pick(:slug)) do
      SOURCES.each_with_object({}) do |source, missing|
        source.constantize.enabled.order(:name).each do |row|
          unset(row.config).each { |env| (missing[env] ||= []) << "#{source} #{row.name}" }
        end
      end
    end
  end

  # Say so in the log, to Sentry, and to a person. The ping and the error
  # name only the variables: a row's name may be above the household's realm.
  # Never raises, because a failed check must not stop the jobs.
  def report!(process)
    missing = find
    return missing if missing.empty?

    missing.each { |env, rows| Rails.logger.warn("missing secret in #{process}: #{env}, needed by #{rows.join(', ')}") }
    message = "Not set in #{process}'s environment: #{missing.keys.sort.join(', ')}"
    Rails.error.report(Missing.new(message), handled: true, severity: :warning, source: "hob.missing_secrets")
    Notify.person(title: "hob is missing secrets", body: "#{message}. What needs them won't work there until they are set.", tags: "warning")
    missing
  rescue StandardError => e
    Rails.logger.warn("missing secrets check failed: #{e.class}: #{e.message}")
    Rails.error.report(e, handled: true, severity: :warning, source: "hob.missing_secrets")
    {}
  end

  # The variables a config names and this process lacks. A secret stored in
  # the row itself wins over its _env, as it does in the models.
  def unset(config)
    config.to_h.filter_map do |key, env|
      next unless key.end_with?("_env") && env.present?

      env.to_s if config[key.delete_suffix("_env")].blank? && ENV[env.to_s].blank?
    end
  end
end
