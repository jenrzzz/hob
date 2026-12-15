module Browse
  # Logins (BROWSE.md, "Logins"): whether a browser's profile is still
  # signed into the sites somebody logged it into by hand. A login expires
  # without telling anyone, and then everything that browses there (the
  # curator's article fetches, an agent's order history) quietly sees what a
  # stranger sees.
  #
  # The browser judges: gofer loads each login's page, calls it signed in
  # or out, and remembers what it was before, so `changed` marks a change
  # once, whoever ran the check. This tells the browser's owner when a login
  # is newly signed out, with a push and a todo, and tells a person once
  # when a browser stops answering at all. Run by BrowseLoginsJob.
  module Logins
    SURFACE = "browse-logins".freeze

    # Where "this browser is not answering" is remembered between runs, so
    # it is said once per outage. Tests set a MemoryStore.
    mattr_accessor :cache

    module_function

    # Every enabled browser visible at the current clearance.
    def sweep!
      Browser.enabled.includes(:principal).order(:name).map { |row| check!(row) }
    end

    def check!(browser)
      logins = browser.adapter.check_logins
      answered!(browser)
      logins.each { |login| signed_out!(browser, login) if login["changed"] && login["status"] == "signed_out" }
      { "browser" => browser.name, "logins" => logins }
    rescue Browse::NotFound => e
      # A gofer from before logins: nothing to check until it is updated.
      Rails.logger.info("browse logins: #{browser.name} has no logins to check (#{e.message})")
      { "browser" => browser.name, "logins" => [], "error" => e.message }
    rescue Browse::Error => e # unreachable, full, or refusing our key
      unreachable!(browser, e)
      { "browser" => browser.name, "logins" => [], "error" => e.message }
    end

    def signed_out!(browser, login)
      site = site_of(login["url"])
      body = [
        "#{browser.name} is no longer signed into #{site} (#{login['name']}): #{login['detail'] || 'signed out'}.",
        "Until it is, whatever browses there through #{browser.name} sees what a stranger sees: the curator's " \
        "articles come back as teasers, and agents meet a sign-in page.",
        "To fix it, on #{host_of(browser.url)}: bin/gofer open #{site}, sign in in the window, then " \
        "bin/gofer login check #{login['name']}."
      ].join("\n\n")
      Notify.person(title: "#{browser.name}: signed out of #{site}", body: body, tags: "key")
      todo!(browser, "Sign #{browser.name} back into #{site}", body)
    end

    # The todo is the owner's, made as them at the browser's realm, in their
    # primary backend unless HOB_BROWSE_TODO_BACKEND names one. A todo that
    # cannot be made is logged: the push has gone either way.
    def todo!(browser, title, notes)
      Clearance.with(browser.realm) do
        Current.set(principal: browser.principal, surface: SURFACE) do
          Todos.create({ "title" => title, "notes" => notes, "backend" => ENV["HOB_BROWSE_TODO_BACKEND"].presence }.compact)
        end
      end
    rescue Todos::Error => e
      Rails.logger.warn("browse logins: no todo for #{title.inspect}: #{e.class.name.demodulize}: #{e.message}")
      nil
    end

    def unreachable!(browser, error)
      Rails.logger.warn("browse logins: #{browser.name}: #{error.class.name.demodulize}: #{error.message}")
      key = outage_key(browser)
      return if store.exist?(key)

      store.write(key, Time.current.iso8601, expires_in: 7.days)
      Notify.person(
        title: "#{browser.name}: not answering",
        body: "hob could not check #{browser.name}'s logins: #{error.message}\n\n" \
              "Until it answers, the curator fetches pages without it (no subscriptions) and agents cannot browse. " \
              "bin/rails \"hob:browse:check[#{browser.name}]\"",
        tags: "warning"
      )
    end

    def answered!(browser)
      store.delete(outage_key(browser))
    end

    def outage_key(browser)
      "browse:logins:unreachable:#{browser.id}"
    end

    def store
      cache || Rails.cache
    end

    def site_of(url)
      URI(url.to_s).host.to_s.sub(/\Awww\./, "").presence || url.to_s
    rescue URI::InvalidURIError
      url.to_s
    end

    def host_of(url)
      URI(url.to_s).host.presence || url.to_s
    rescue URI::InvalidURIError
      url.to_s
    end
  end
end
