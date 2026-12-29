module Sentinel
  # Requests and petitions merged into one list by (created_at, id), newest
  # first, filtered, and cut after PAGE. The cursor is that pair, so a page
  # never repeats or skips a row however many arrive meanwhile.
  #
  #   page = Sentinel::History.new({ agent: "muse" }, before: params[:before])
  #   page.rows; page.next_cursor   # nil on the last page
  class History
    PAGE = 50
    KINDS = %w[requests petitions releases].freeze
    FILTERS = %i[agent capability status kind].freeze

    def self.agents = Principal.agents.order(:name).pluck(:name)
    def self.capabilities = Capability.order(:name).pluck(:name)
    def self.statuses = (SentinelRequest::STATUSES + Petition::STATUSES).uniq.sort

    attr_reader :rows, :next_cursor

    def initialize(filters, before: nil)
      @filters = filters
      @before = parse_cursor(before)
      found = scopes.flat_map { |scope| narrow(scope).order(created_at: :desc, id: :desc).limit(PAGE + 1).to_a }
      found.sort_by! { |row| [ row.created_at, row.id ] }.reverse!
      @rows = found.first(PAGE)
      last = @rows.last
      @next_cursor = "#{last.created_at.utc.iso8601(6)}~#{last.id}" if found.size > PAGE && last
    end

    private

    def scopes
      scopes = []
      unless @filters[:kind] == "petitions"
        scope = SentinelRequest.includes(:capability, :principal, :decider)
        scope = scope.where(capability: Capability.where(name: @filters[:capability])) if @filters[:capability]
        # What went down a realm, or asked to (SENTINEL.md, "Releases").
        scope = scope.where.not(release: nil) if @filters[:kind] == "releases"
        scopes << scope
      end
      unless %w[requests releases].include?(@filters[:kind])
        scope = Petition.includes(:principal, :decider)
        scope = scope.where(capability_name: @filters[:capability]) if @filters[:capability]
        scopes << scope
      end
      scopes
    end

    def narrow(scope)
      scope = scope.where(principal: Principal.find_by(name: @filters[:agent])) if @filters[:agent]
      scope = scope.where(status: @filters[:status]) if @filters[:status]
      scope = scope.where("(#{scope.table_name}.created_at, #{scope.table_name}.id) < (?, ?)", *@before) if @before
      scope
    end

    def parse_cursor(value)
      time, id = value.to_s.split("~", 2)
      return nil if time.blank? || id.blank?

      [ Time.iso8601(time), id ]
    rescue ArgumentError
      nil
    end
  end
end
