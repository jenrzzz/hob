require "test_helper"

# Code TODOs (CODE_TODOS.md): what counts as an item, and how a repo's
# items and the project's todos are reconciled.
class CodeTodosTest < ActiveSupport::TestCase
  Fake = Todos::Backends::Fake
  SHA = "c0ffee0000000000000000000000000000000001".freeze

  setup do
    todo_backend("jenner-of", realm: "personal", primary: true)
    @list = Fake.store("jenner-of").add_list("Code TODOs", path: "Meta")
    @files = {
      "jenrzzz/salver" => {
        "src/theme.cpp" => "int x;\n// TODO: Refactor method to make it cleaner\nint y; // Uncompressed size. TODO: Check\n",
        "lib/miniz/third_party/miniz.c" => "/* TODO: not ours */\n",
        "README.md" => "See TODO.md. TODO: prose is not read\n"
      }
    }
    @paths = []
    @missing = []
  end

  teardown { Fake.reset! }

  def tarball(repo, files)
    tar = StringIO.new
    Gem::Package::TarWriter.new(tar) do |writer|
      files.each do |path, content|
        writer.add_file_simple("#{repo.tr('/', '-')}-#{SHA[0, 7]}/#{path}", 0o644, content.bytesize) { |io| io.write(content) }
      end
    end
    gz = StringIO.new
    Zlib::GzipWriter.wrap(gz) { |z| z.write(tar.string) }
    gz.string
  end

  def github
    Upkeep::Checks::Client.new(transport: lambda do |path|
      @paths << path
      repo = path[%r{\A/repos/([^/]+/[^/]+)}, 1]
      raise Upkeep::Checks::Error, "HTTP 404 #{path}" if repo && @missing.include?(repo)

      case path
      when %r{\A/repos/[^/]+/[^/]+\z} then { "default_branch" => "main" }
      when %r{/commits/main\z} then { "sha" => SHA }
      when %r{/tarball/#{SHA}\z} then tarball(repo, @files.fetch(repo))
      else raise Upkeep::Checks::Error, "HTTP 404 #{path}"
      end
    end)
  end

  def sync(**opts)
    with_env("HOB_CODE_TODOS_LIST" => "jenner-of:Code TODOs", "HOB_CODE_TODOS_REPOS" => @files.keys.join(",")) do
      CodeTodos.sync!(github: github, **opts)
    end
  end

  def with_env(vars)
    old = vars.keys.index_with { |k| ENV[k] }
    vars.each { |k, v| ENV[k] = v }
    yield
  ensure
    old.each { |k, v| ENV[k] = v }
  end

  def todos(status: "all")
    Todos.list("list" => "jenner-of:#{@list}", "status" => status, "limit" => 500)["todos"]
  end

  test "comment TODOs become todos in the project; vendored code and prose do not" do
    report = sync
    assert_equal [ "jenrzzz/salver" ], report.repos
    assert_equal [ "salver: Check", "salver: Refactor method to make it cleaner" ], todos.map { |t| t["title"] }.sort
    todo = todos.find { |t| t["title"].include?("Refactor") }
    assert_match %r{a TODO in src/theme.cpp:2, jenrzzz/salver}, todo["notes"]
    assert_match %r{https://github.com/jenrzzz/salver/blob/#{SHA}/src/theme.cpp#L2}, todo["notes"]
    assert_match(/^hob-code-todo: jenrzzz\/salver \h{16}$/, todo["notes"])
    assert_includes @paths, "/repos/jenrzzz/salver/tarball/#{SHA}"
  end

  test "a second run makes nothing new, and an item moved within its file keeps its todo" do
    sync
    @files["jenrzzz/salver"]["src/theme.cpp"] = "\n\n\n// TODO: Refactor method to make it cleaner\n// Uncompressed size. TODO: Check\n"
    report = sync
    assert_empty report.created
    assert_empty report.completed
    assert_equal 2, report.kept
    assert_equal 2, todos.size
  end

  test "an item gone from the code completes its todo; one a person completed is not made again" do
    sync
    done_by_hand = todos.find { |t| t["title"].include?("Check") }
    Todos.complete(done_by_hand["id"])
    @files["jenrzzz/salver"]["src/theme.cpp"] = "// TODO: Check\n"
    report = sync

    assert_equal [ "jenrzzz/salver: salver: Refactor method to make it cleaner" ], report.completed
    assert_empty report.created, "\"Check\" is still in the code, and its todo was completed by hand"
    assert_equal [], todos(status: "open").map { |t| t["title"] }
  end

  test "a repo GitHub would not give us keeps its todos" do
    sync
    @missing << "jenrzzz/salver"
    report = sync
    assert_equal({ "jenrzzz/salver" => "HTTP 404 /repos/jenrzzz/salver" }, report.errors)
    assert_empty report.completed
    assert_equal 2, todos(status: "open").size
  end

  test "TODO files give their unchecked boxes, with continuation lines" do
    @files = { "jenrzzz/infra" => { "TODO.md" => <<~MD, "docs/TODOS.md" => "Design notes.\n- a plain bullet\n" } }
      # Follow-ups

      - [x] Finished thing.
      - [ ] Finish Pocket ID. Live at `id.amber.place`;
        remaining: test phone sign-in.
      - [ ] Reconcile chatelaine's route.
    MD
    sync
    titles = todos.map { |t| t["title"] }.sort
    assert_equal [ "infra: Finish Pocket ID. Live at `id.amber.place`; remaining: test phone sign-in.",
                   "infra: Reconcile chatelaine's route." ], titles
    assert_match %r{an open item in TODO.md:4, jenrzzz/infra}, todos.find { |t| t["title"].include?("Pocket") }["notes"]
  end

  test "the per-run cap holds back the rest for the next run" do
    @files["jenrzzz/salver"]["src/many.rb"] = (1..5).map { |i| "# TODO item #{i}" }.join("\n")
    report = with_env("HOB_CODE_TODOS_MAX_CREATES" => "3") { sync }
    assert_equal 3, report.created.size
    assert_equal 4, report.skipped
    assert_equal 7, sync.created.size + 3
  end

  test "skipped repos are not read, whether named or discovered, and their todos are left alone" do
    sync
    @files["jenrzzz/salver"]["src/theme.cpp"] = ""
    report = with_env("HOB_CODE_TODOS_SKIP_REPOS" => " JenRZZZ/salver ") { sync }
    assert_empty report.repos
    assert_empty report.completed
    assert_equal 2, todos(status: "open").size

    discovered = Upkeep::Checks::Client.new(transport: lambda do |path|
      [ { "full_name" => "jenrzzz/a" }, { "full_name" => "jenrzzz/skipme" }, { "full_name" => "jenrzzz/f", "fork" => true },
        { "full_name" => "someone/else" } ] if path.start_with?("/user/repos")
    end)
    with_env("HOB_CODE_TODOS_SKIP_REPOS" => "jenrzzz/skipme", "HOB_CODE_TODOS_REPOS" => nil) do
      assert_equal [ "jenrzzz/a" ], CodeTodos.repos(discovered)
    end
  end

  test "doc/ is generated output, and is not read" do
    @files["jenrzzz/salver"]["doc/app/js/darkfish.js"] = "// TODO: add relative path\n"
    assert_equal 2, sync.created.size
  end

  test "dry runs report without writing" do
    report = sync(dry_run: true)
    assert_equal 2, report.created.size
    assert_empty todos
  end

  test "a list that is not there is an error before anything is read" do
    error = assert_raises(CodeTodos::Error) do
      with_env("HOB_CODE_TODOS_LIST" => "jenner-of:Nope") { CodeTodos.sync!(github: github) }
    end
    assert_match(/make the project in OmniFocus/, error.message)
    assert_empty @paths
  end

  test "the scanner tells comments from code and prose" do
    scanner = CodeTodos::Scanner.new(repo: "o/r", sha: SHA)
    found = ->(line) { scanner.comments([ line ]).map(&:last) }
    assert_equal [ "fix this" ], found.("  # TODO fix this")
    assert_equal [ "fix this" ], found.("x = 1 // TODO(jenner): fix this")
    assert_equal [ "fix this" ], found.("/* TODO: fix this */")
    assert_equal [ "fix this" ], found.(" * TODO: fix this")
    assert_equal [ "" ], found.("// TODO")
    assert_empty found.("TODO = { \"id\" => 1 }")
    assert_empty found.("# Routing/cert loading is still TODO.")
    assert_empty found.("puts \"TODO: in a string\"")
    assert_empty found.("assert_equal [ \"x\" ], found.(\"  # TODO fix this\")")
    assert_empty found.("#   `// TODO: x`, or \"TODO:\" later in a comment")
    assert_equal [ "x" ], found.("# don't forget. TODO: x")
    assert_empty found.("#   TODO.\", in prose")
  end
end
