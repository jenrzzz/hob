require "digest"
require "net/http"
require "rubygems/package"
require "zlib"

# Code TODOs (CODE_TODOS.md): the household's repos' TODO comments, and the
# open items of their TODO.md files, kept as todos in one project.
# CodeTodosSyncJob runs it on the clock:
#
#   1. Read each repo's default branch from GitHub as a tarball.
#   2. Scan it (CodeTodos::Scanner) for items, each with a stable key.
#   3. Reconcile with the project: an item with no todo gets one; an open
#      todo whose item is gone from the code is completed. A todo a person
#      completed or dropped while its item is still in the code stays that
#      way: it is not made again.
#
# A todo knows its item by a marker line at the end of its notes,
# "hob-code-todo: <owner/repo> <key>". The key is a hash of the repo, the
# path, the item's text, and which occurrence of that text in the file it
# is, so moving a TODO within its file keeps its todo, and editing the
# text or moving it to another file is a new one.
#
# Only repos read in full this run are reconciled: a repo GitHub would not
# give us has its todos left alone, so an outage never completes them.
module CodeTodos
  class Error < StandardError; end

  MARKER = "hob-code-todo:".freeze
  MARKER_LINE = /^#{Regexp.escape(MARKER)} (?<repo>\S+) (?<key>\h+)\s*$/
  # The most todos one run makes, so a first sweep of a big repo arrives a
  # batch at a time rather than all at once.
  DEFAULT_MAX_CREATES = 50

  Report = Struct.new(:repos, :created, :completed, :kept, :skipped, :errors, keyword_init: true) do
    def to_s
      parts = [ "repos #{repos.join(', ').presence || 'none'}", "created #{created.size}", "completed #{completed.size}",
                "kept #{kept}" ]
      parts << "held back #{skipped} over the per-run cap" if skipped.positive?
      parts << "errors #{errors.inspect}" if errors.any?
      parts.join("; ")
    end
  end

  module_function

  def token
    ENV["HOB_CODE_TODOS_GITHUB_TOKEN"].presence || ENV["HOB_GITHUB_TOKEN"].presence
  end

  # The project todos go to: HOB_CODE_TODOS_LIST, a list id
  # ("jenner-omnifocus:abc123") or "<backend>:<project name>".
  def list_setting
    ENV["HOB_CODE_TODOS_LIST"].presence
  end

  def configured?
    token.present? && list_setting.present?
  end

  def max_creates
    (ENV["HOB_CODE_TODOS_MAX_CREATES"].presence || DEFAULT_MAX_CREATES).to_i.clamp(1, 500)
  end

  # HOB_CODE_TODOS_REPOS ("jenrzzz/hob,jenrzzz/infra"), or failing that every
  # repo the token can read that one of HOB_UPKEEP_OWNERS owns, not a fork
  # and not archived; less HOB_CODE_TODOS_SKIP_REPOS either way.
  def repos(github)
    named = csv("HOB_CODE_TODOS_REPOS")
    found = named.any? ? named : discovered(github)
    skip = csv("HOB_CODE_TODOS_SKIP_REPOS").map(&:downcase)
    found.reject { |repo| skip.include?(repo.downcase) }
  end

  def discovered(github)
    owners = Upkeep.owners
    found = []
    (1..10).each do |page|
      batch = Array(github.get("/user/repos?per_page=100&page=#{page}&sort=full_name"))
      found += batch.reject { |r| r["fork"] || r["archived"] }.map { |r| r["full_name"] }
                    .select { |name| owners.include?(name.split("/").first) }
      break if batch.size < 100
    end
    found.sort
  end

  def csv(name)
    ENV[name].to_s.split(",").map(&:strip).reject(&:empty?)
  end

  # The list id behind list_setting, which must name an active project.
  def resolve_list!(setting = list_setting)
    backend, rest = Todos.parse_id(setting)
    lists = Todos.lists("backend" => backend)["lists"]
    found = lists.find { |l| l["id"] == setting } || lists.find { |l| l["name"].strip == rest.strip }
    raise Error, "no active list #{setting.inspect}: make the project in OmniFocus, or fix HOB_CODE_TODOS_LIST" if found.nil?

    found["id"]
  end

  # -> Report
  def sync!(github: Upkeep::Checks::Client.new(token: token), dry_run: false, only: nil)
    list = resolve_list!
    report = Report.new(repos: [], created: [], completed: [], kept: 0, skipped: 0, errors: {})
    existing = existing_todos(list)
    budget = max_creates

    (only.presence || repos(github)).each do |repo|
      items = begin
        scan(github, repo)
      rescue Error, Upkeep::Checks::Error => e
        report.errors[repo] = e.message
        next
      end
      report.repos << repo

      mine = existing.fetch(repo, {})
      items.each do |item|
        if mine.key?(item.key)
          report.kept += 1
        elsif budget.zero?
          report.skipped += 1
        else
          budget -= 1
          report.created << "#{repo}: #{item.title}"
          Todos.create(item.attributes(list)) unless dry_run
        end
      end

      present = items.map(&:key).to_set
      mine.each do |key, todo|
        next if present.include?(key) || todo["status"] != "open"

        report.completed << "#{repo}: #{todo['title']}"
        Todos.complete(todo["id"]) unless dry_run
      end
    end
    report
  end

  # { "owner/repo" => { key => todo } } for every todo in the list that
  # carries a marker, whatever its status.
  def existing_todos(list)
    todos = Todos.list("list" => list, "status" => "all", "q" => MARKER, "limit" => Todos::MAX_LIMIT)["todos"]
    todos.each_with_object(Hash.new { |h, k| h[k] = {} }) do |todo, found|
      match = todo["notes"].to_s.match(MARKER_LINE)
      next if match.nil?

      held = found[match[:repo]][match[:key]]
      # Two todos for one item (made by hand, or a race): the open one counts.
      found[match[:repo]][match[:key]] = todo if held.nil? || held["status"] != "open"
    end
  end

  def scan(github, repo)
    meta = github.get("/repos/#{repo}")
    branch = meta["default_branch"].presence || raise(Error, "#{repo} has no default branch")
    sha = github.get("/repos/#{repo}/commits/#{branch}")["sha"]
    tarball = github.download("/repos/#{repo}/tarball/#{sha}")
    Scanner.new(repo: repo, sha: sha).scan_tarball(tarball)
  end

  Item = Struct.new(:repo, :sha, :path, :line, :text, :kind, :key, keyword_init: true) do
    def title
      short = repo.split("/").last
      words = text.presence || "TODO at #{path}:#{line}"
      "#{short}: #{words.squish.truncate(120)}"
    end

    def notes
      where = kind == :checkbox ? "an open item in" : "a TODO in"
      [ text.presence, "#{where} #{path}:#{line}, #{repo}", "https://github.com/#{repo}/blob/#{sha}/#{path}#L#{line}", "",
        "#{MARKER} #{repo} #{key}" ].compact.join("\n")
    end

    def attributes(list)
      { "title" => title, "notes" => notes, "list" => list }
    end
  end

  # Finds the items in one repo's files. Two kinds:
  #
  # - a TODO comment: TODO right after a comment opener (`# TODO fix`,
  #   `// TODO: x`, `/* TODO */`), or "TODO:" later in a comment
  #   (`// Uncompressed size. TODO: Check`). A TODO in code or prose ("still
  #   TODO.", `TODO = {`) is not one. Markdown is prose and is not read for
  #   these.
  # - an unchecked box (`- [ ] ...`) in a file named TODO or TODOS (.md,
  #   .markdown, .txt, or none), with its indented continuation lines.
  #
  # Vendored and generated trees (doc/ is rdoc's and yard's output), big
  # files, and binaries are skipped.
  class Scanner
    SKIP_DIRS = %w[.git node_modules vendor doc third_party third-party bower_components dist build coverage tmp log .bundle
                   .venv venv __pycache__ .terraform].freeze
    SKIP_FILES = /(\.min\.(js|css)|\.map|\.lock|-lock\.json|\.svg|\.snap)\z/i
    TODO_FILE = /\ATODOS?(\.(md|markdown|txt))?\z/i
    PROSE = /\.(md|markdown|rst|txt|adoc)\z/i
    MAX_FILE = 512 * 1024
    MAX_TARBALL = 200 * 1024 * 1024

    OPENER = %r{(?:\A\s*\*+|(?:\A|\s)(?:\#+|//+|/\*+|<!--|--|;+))}
    TODO_COMMENT = /#{OPENER}\s*(?<lead>.*?)\bTODO\b(?<tail>\([^)]*\))?(?<colon>:)?(?=\s|\z)\s*(?<text>.*)\z/
    CLOSERS = %r{\s*(\*/|-->)\s*\z}
    CHECKBOX = /\A(?<indent>\s*)[-*+]\s+\[ \]\s+(?<text>.*)\z/
    LIST_ITEM = /\A\s*([-*+]|\d+[.)])\s/

    def initialize(repo:, sha:)
      @repo = repo
      @sha = sha
    end

    def scan_tarball(bytes)
      raise Error, "#{@repo}: tarball over #{MAX_TARBALL / 1024 / 1024} MB" if bytes.bytesize > MAX_TARBALL

      items = []
      files = 0
      Zlib::GzipReader.wrap(StringIO.new(bytes)) do |gz|
        Gem::Package::TarReader.new(gz) do |tar|
          tar.each do |entry|
            next unless entry.file?

            # GitHub's tarballs put everything under "<owner>-<repo>-<sha>/".
            path = entry.full_name.split("/", 2).last
            next if path.blank? || skip?(path, entry.header.size)

            files += 1
            items.concat(scan_file(path, entry.read.to_s))
          end
        end
      end
      raise Error, "#{@repo}: the tarball held no files" if files.zero?

      items
    rescue Zlib::Error, Gem::Package::TarInvalidError, Gem::Package::Error => e
      raise Error, "#{@repo}: could not read the tarball: #{e.message}"
    end

    def skip?(path, size)
      parts = path.split("/")
      size > MAX_FILE || parts[0..-2].any? { |dir| SKIP_DIRS.include?(dir) } || parts.last.match?(SKIP_FILES)
    end

    def scan_file(path, content)
      return [] if content.byteslice(0, 8000).to_s.include?("\0")

      content = content.dup.force_encoding(Encoding::UTF_8).scrub("")
      lines = content.split("\n", -1)
      name = File.basename(path)
      found = if name.match?(TODO_FILE) then checkboxes(lines)
      elsif name.match?(PROSE) then []
      else comments(lines)
      end
      keyed(path, found)
    end

    # -> [[line number, text]]
    def comments(lines)
      lines.each_with_index.filter_map do |line, index|
        next unless line.include?("TODO")

        match = line.match(TODO_COMMENT)
        next if match.nil? || (match[:lead].present? && match[:colon].nil?)
        # Inside a string or backticks: an example of a TODO, not one.
        before = line[0, match.begin(:lead) + match[:lead].size]
        next if before.scan(/(?<!\\)"/).size.odd? || before.count("`").odd?

        [ index + 1, match[:text].sub(CLOSERS, "").strip ]
      end
    end

    def checkboxes(lines)
      found = []
      lines.each_with_index do |line, index|
        match = line.match(CHECKBOX)
        next if match.nil?

        depth = match[:indent].size
        text = [ match[:text].strip ]
        lines[(index + 1)..].each do |more|
          break if more.strip.empty? || more.match?(LIST_ITEM) || more[/\A\s*/].size <= depth

          text << more.strip
        end
        found << [ index + 1, text.join(" ") ]
      end
      found
    end

    def keyed(path, found)
      seen = Hash.new(0)
      kind = File.basename(path).match?(TODO_FILE) ? :checkbox : :comment
      found.map do |line, text|
        normalized = text.squish
        occurrence = (seen[normalized] += 1)
        key = Digest::SHA256.hexdigest([ @repo, path, normalized, occurrence ].join("\0"))[0, 16]
        Item.new(repo: @repo, sha: @sha, path: path, line: line, text: normalized, kind: kind, key: key)
      end
    end
  end
end
