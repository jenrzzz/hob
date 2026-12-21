require "test_helper"

# What bin/jobs says at startup about secrets its environment lacks.
class MissingSecretsTest < ActiveSupport::TestCase
  setup do
    ENV.delete("HOB_TEST_CALDAV_KEY")
    @url = ENV["HOB_NOTIFY_URL"]
    ENV["HOB_NOTIFY_URL"] = "https://ntfy.example/house"
    @pings = []
    Notify.transport = ->(_url, title, body, _headers) { @pings << [ title, body ]; 200 }
  end

  teardown do
    ENV.delete("HOB_TEST_CALDAV_KEY")
    ENV["HOB_NOTIFY_URL"] = @url
    Notify.transport = nil
  end

  test "an unset variable is found with every enabled row that names it, whatever the clearance" do
    calendar_backend("a-cal", kind: "fastmail", realm: "personal")
    calendar_backend("b-cal", kind: "fastmail")
    calendar_backend("off", kind: "fastmail").update!(enabled: false)
    clearance!("household")
    assert_equal({ "HOB_TEST_CALDAV_KEY" => [ "CalendarBackend a-cal", "CalendarBackend b-cal" ] }, MissingSecrets.find)
    assert_equal "household", Clearance.current
  end

  test "a blank variable is missing; a set one, or a secret in the row, is not" do
    calendar_backend("cal", kind: "fastmail")
    ENV["HOB_TEST_CALDAV_KEY"] = ""
    assert_equal [ "HOB_TEST_CALDAV_KEY" ], MissingSecrets.find.keys
    ENV["HOB_TEST_CALDAV_KEY"] = "set"
    assert_empty MissingSecrets.find
    assert_empty MissingSecrets.unset("key" => "stored", "key_env" => "HOB_TEST_UNSET")
    assert_equal [ "HOB_TEST_UNSET" ], MissingSecrets.unset("url_env" => "HOB_TEST_UNSET")
  end

  test "one ping and one error name the variables and never the rows" do
    calendar_backend("secret-cal", kind: "fastmail", realm: "personal")
    report = assert_error_reported(MissingSecrets::Missing) { MissingSecrets.report!("hob-jobs") }
    assert_equal :warning, report.severity
    assert_equal 1, @pings.size
    [ report.error.message, @pings.first.last ].each do |text|
      assert_includes text, "HOB_TEST_CALDAV_KEY"
      assert_no_match(/secret-cal/, text)
    end
  end

  test "nothing missing says nothing" do
    assert_no_error_reported { assert_empty MissingSecrets.report!("hob-jobs") }
    assert_empty @pings
  end

  test "a check that fails is reported and never raises" do
    original = MissingSecrets.method(:find)
    MissingSecrets.define_singleton_method(:find) { raise "boom" }
    assert_error_reported(RuntimeError) { assert_empty MissingSecrets.report!("hob-jobs") }
  ensure
    MissingSecrets.define_singleton_method(:find, original)
  end

  test "every table of enabled rows with a config is covered" do
    connection = ActiveRecord::Base.connection
    tables = connection.tables.select { |table| (%w[config enabled] - connection.columns(table).map(&:name)).empty? }
    assert_equal (tables - [ "capabilities" ]).sort, MissingSecrets::SOURCES.map { |source| source.constantize.table_name }.sort
  end

  test "bin/jobs runs the check as it starts" do
    calendar_backend("cal", kind: "fastmail")
    SolidQueue::Supervisor.lifecycle_hooks[:start].each { |hook| hook.call(nil) }
    assert_equal 1, @pings.size
  end
end
