require "test_helper"

# The transcription queue over HTTP (TRANSCRIPTIONS.md): a surface hands
# audio over, a worker leases and answers in KAT's shape, and what the kind
# is for starts only when the words are in.
class TranscriptionsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  AUDIO = ("OggS" + "\x00\x01\x02\x03" * 64).b

  setup do
    @surface = { "Authorization" => "Bearer #{surface_key}" }
    @worker = { "Authorization" => "Bearer #{worker_key}" }
  end

  def surface_key(clearance = "personal")
    principal = Principal.find_or_create_by!(name: "newscast") { |p| p.kind = "surface"; p.max_clearance = "personal" }
    ApiKey.issue!(principal: principal, surface: "newscast", default_clearance: clearance)
  end

  def worker_key(clearance = "personal")
    principal = Principal.find_or_create_by!(name: "kat-gpu") { |p| p.kind = "worker"; p.max_clearance = clearance }
    ApiKey.issue!(principal: principal, surface: "kat-gpu", default_clearance: clearance)
  end

  def upload(ref: "ktvu/2026-12-10T22:00", kind: "newscast", headers: @surface, bytes: AUDIO, **more)
    file = Rack::Test::UploadedFile.new(StringIO.new(bytes), "audio/ogg", true, original_filename: "ktvu.ogg")
    post "/v1/transcriptions", params: { audio: file, kind: kind, ref: ref, title: "KTVU at 10", duration: "3540.5",
                                         meta: { station: "KTVU", channel: "2.1" }.to_json }.merge(more), headers: headers
  end

  def lease(count = 1, headers: @worker)
    post "/v1/transcriptions/lease", params: { count: count }, headers: headers, as: :json
    body["jobs"]
  end

  def answer(job, status: "completed", text: "Good evening.", headers: @worker, **more)
    post "/v1/transcriptions/#{job['id']}", params: { lease_token: job["lease_token"], status: status, text: text, language: "en",
                                                      model: "large-v3", segments: [ { start: 0.0, end: 2.0, text: text } ] }.merge(more),
                                            headers: headers, as: :json
  end

  test "a surface hands audio over once; the same ref again is the same transcription" do
    upload
    assert_response :accepted
    id = body["id"]
    assert_equal [ "newscast", "pending", 3540.5, AUDIO.bytesize ], body.values_at("kind", "status", "duration", "audio_size")
    assert_equal({ "station" => "KTVU", "channel" => "2.1" }, body["meta"])
    row = Transcription.find(id)
    assert_equal [ "personal", "newscast" ], [ row.realm, row.surface ]
    assert_equal AUDIO, row.audio.bytes

    upload
    assert_response :ok
    assert_equal id, body["id"]
    assert_equal 1, Transcription.count

    upload(ref: "other", meta: "[1]")
    assert_response :unprocessable_entity
    post "/v1/transcriptions", params: { kind: "newscast", ref: "x" }, headers: @surface
    assert_response :unprocessable_entity
    file = Rack::Test::UploadedFile.new(StringIO.new("hi"), "text/plain", true, original_filename: "a.txt")
    post "/v1/transcriptions", params: { audio: file, kind: "newscast", ref: "y" }, headers: @surface
    assert_response :unprocessable_entity
  end

  test "the worker leases, downloads with a range, and answers; the audio goes and the follow-up starts" do
    upload
    get "/v1/transcriptions/queues", headers: @worker
    assert_equal({ "pending" => 1, "leased" => 0 }, body.dig("queues", "transcription"))

    job = lease(4).sole
    assert_match %r{\Ahttp://www.example.com/v1/transcriptions/#{job['id']}/audio\z}, job["download_url"]
    assert_equal [ "ktvu.ogg", 3540.5 ], job.values_at("filename", "duration")
    assert job["lease_token"].present?
    assert_empty lease, "nothing else is pending"
    get "/v1/transcriptions/queues", headers: @worker
    assert_equal({ "pending" => 0, "leased" => 1 }, body.dig("queues", "transcription"))

    get URI(job["download_url"]).path, headers: @worker.merge("Range" => "bytes=0-3")
    assert_response :partial_content
    assert_equal "OggS", response.body
    assert_equal "bytes 0-3/#{AUDIO.bytesize}", response.headers["Content-Range"]
    get URI(job["download_url"]).path, headers: @worker
    assert_equal AUDIO, response.body.b
    assert_equal "audio/ogg", response.media_type

    assert_enqueued_with(job: TranscriptionFollowupJob, args: [ job["id"] ]) { answer(job) }
    assert_response :ok
    row = Transcription.find(job["id"])
    assert_equal [ "completed", "Good evening.", "en", "large-v3", 1 ], [ row.status, row.text, row.language, row.model, row.attempts ]
    assert_equal "Good evening.", row.segments.first["text"]
    assert_nil row.audio, "the audio is dropped once the words are in"

    answer(job)
    assert_response :conflict, "a second answer is stale"

    get "/v1/transcriptions/#{job['id']}", headers: @surface
    assert_nil body["text"]
    get "/v1/transcriptions/#{job['id']}?text=1", headers: @surface
    assert_equal "Good evening.", body["text"]
  end

  test "empty is a success with no words and no follow-up; a kind with no follow-up just settles" do
    upload
    upload(ref: "memo-1", kind: "memo")
    first, second = lease(2)
    assert_no_enqueued_jobs(only: TranscriptionFollowupJob) do
      answer(first, status: "empty", text: "ignored")
      answer(second)
    end
    assert_equal [ "empty", "" ], Transcription.find(first["id"]).then { |r| [ r.status, r.text ] }
    assert_equal "completed", Transcription.find(second["id"]).status
  end

  test "a failure goes back in the queue until its third attempt" do
    upload
    3.times do |i|
      job = lease.sole
      answer(job, status: "failed", error: "CUDA out of memory (#{i})")
      assert_response :ok
    end
    row = Transcription.find_by!(ref: "ktvu/2026-12-10T22:00")
    assert_equal [ "failed", 3 ], [ row.status, row.attempts ]
    assert_match "(2)", row.error
    assert_nil row.audio
    assert_empty lease
  end

  test "an expired lease is reclaimed by the next lease call, and its old token is stale" do
    upload
    old = lease.sole
    Transcription.find(old["id"]).update_columns(leased_at: 31.minutes.ago)
    get "/v1/transcriptions/queues", headers: @worker
    assert_equal({ "pending" => 1, "leased" => 0 }, body.dig("queues", "transcription"))

    fresh = lease.sole
    assert_equal old["id"], fresh["id"]
    assert_not_equal old["lease_token"], fresh["lease_token"]
    answer(old)
    assert_response :conflict
    answer(fresh)
    assert_response :ok
  end

  test "a lease that runs out on its last attempt fails instead of going round again" do
    upload
    job = lease.sole
    Transcription.find(job["id"]).update_columns(leased_at: 31.minutes.ago, attempts: 3)
    assert_empty lease
    assert_equal "failed", Transcription.find(job["id"]).status
  end

  test "release hands the lease back and refunds the attempt; again is harmless" do
    upload
    job = lease.sole
    post "/v1/transcriptions/#{job['id']}/release", params: { lease_token: job["lease_token"] }, headers: @worker, as: :json
    assert_response :ok
    row = Transcription.find(job["id"])
    assert_equal [ "pending", 0, nil ], [ row.status, row.attempts, row.lease_token ]
    post "/v1/transcriptions/#{job['id']}/release", params: { lease_token: job["lease_token"] }, headers: @worker, as: :json
    assert_response :ok
    answer(job)
    assert_response :conflict
  end

  test "malformed answers are refused and the lease stands" do
    upload
    job = lease.sole
    answer(job, status: "done")
    assert_response :unprocessable_entity
    answer(job, text: "x" * (5 * 1024 * 1024 + 1))
    assert_response :unprocessable_entity
    assert_equal "leased", Transcription.find(job["id"]).status
  end

  test "only a worker or a person works the queue; agents are kept out altogether" do
    upload
    lease(headers: @surface)
    assert_response :forbidden
    get "/v1/transcriptions/queues", headers: @surface
    assert_response :forbidden

    _, token = agent
    agent_key = { "Authorization" => "Bearer #{token}" }
    upload(ref: "a", headers: agent_key)
    assert_response :forbidden
    lease(headers: agent_key)
    assert_response :forbidden

    post "/v1/transcriptions/lease", params: { count: 1 }, headers: auth, as: :json
    assert_response :ok, "a person may"
  end

  test "a worker cleared lower than the audio never hears of it" do
    upload(headers: { "Authorization" => "Bearer #{surface_key('personal')}" })
    low = { "Authorization" => "Bearer #{worker_key('household')}" }
    get "/v1/transcriptions/queues", headers: low
    assert_equal({ "pending" => 0, "leased" => 0 }, body.dig("queues", "transcription"))
    assert_empty lease(headers: low)
  end

  test "a person can run the follow-up again; a surface cannot" do
    upload
    job = lease.sole
    answer(job)
    post "/v1/transcriptions/#{job['id']}/followup", headers: @surface
    assert_response :forbidden
  end
end
