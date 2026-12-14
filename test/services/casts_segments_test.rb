require "test_helper"

# Guest segments (Casts::Segments): an agent a cast names in `guests` hands
# over a recorded mp3 for an edition, ahead of time. ffprobe is stood in
# for, so the bytes need only look like an mp3.
class CastsSegmentsTest < ActiveSupport::TestCase
  MP3 = ("ID3\x04\x00\x00\x00\x00\x00\x00" + "x" * 200).b.freeze
  FRAME = ("\xFF\xFB\x90\x64" + "x" * 200).b.freeze
  GUESTS = [ { "key" => "skip", "name" => "Skipsy", "principal" => "skipsy", "max_seconds" => 60 },
             { "key" => "marl", "name" => "Marley", "principal" => "marley" } ].freeze

  setup do
    @cast = cast!(guests: GUESTS)
    @skipsy, = agent("skipsy", clearance: "intimate")
    @marley, = agent("marley", clearance: "personal")
    @seconds = 42.5
    @probe = Casts::Mixer.method(:probe)
    seconds = -> { @seconds }
    Casts::Mixer.define_singleton_method(:probe) { |_path| seconds.call }
  end

  teardown do
    Casts::Mixer.define_singleton_method(:probe, @probe)
  end

  def submit(principal = @skipsy, realm: "personal", **more)
    as(principal, realm: realm) do
      Casts::Segments.submit!(@cast, principal: principal, audio: MP3, transcript: "Skipsy here, with the weather.", **more)
    end
  end

  test "a guest's mp3 is kept for the edition at the cast's realm, as a segment clip" do
    segment = submit(headline: "The weather, briefly", edition: "2026-12-15")
    assert_equal [ "2026-12-15", "skip", "skipsy", "personal" ], [ segment.edition, segment.guest, segment.principal, segment.realm ]
    assert_equal "The weather, briefly", segment.headline
    assert_equal 42.5, segment.seconds
    assert_equal "Skipsy", segment.guest_name
    assert_equal "pending", segment.episode_state

    clip = segment.clip
    assert_equal [ "segment", "personal", MP3 ], [ clip.kind, clip.realm, clip.bytes ]
    assert_equal AudioClip.key_for("segment", @cast.id, "2026-12-15", "skip", Digest::SHA256.hexdigest(MP3)), clip.key
    assert_equal MP3.bytesize, segment.audio_size
    assert_empty @cast.episodes, "handing a segment over makes no episode"
  end

  test "the edition defaults to today where the household is" do
    ENV["HOB_TIME_ZONE"] = "Pacific/Kiritimati"
    travel_to Time.utc(2026, 12, 14, 12) do
      assert_equal "2026-12-15", submit.edition
    end
  ensure
    ENV.delete("HOB_TIME_ZONE")
  end

  test "an mpeg frame without an id3 tag is an mp3 too" do
    segment = as(@skipsy, realm: "personal") { Casts::Segments.submit!(@cast, principal: "skipsy", audio: FRAME, transcript: "hi") }
    assert_equal FRAME, segment.clip.bytes
  end

  test "only a guest of this cast may hand one over" do
    stranger, = agent("stranger", clearance: "personal")
    error = assert_raises(Casts::Invalid) { submit(stranger) }
    assert_equal "stranger is not a guest on briefing", error.message
  end

  test "bytes that are not an mp3 are refused, whatever they claim to be" do
    [ "RIFF....WAVEfmt ".b, "\xFF\xF1\x50\x80".b + "x" * 20, "%PDF-1.4".b ].each do |bytes|
      error = assert_raises(Casts::Invalid) do
        as(@skipsy, realm: "personal") { Casts::Segments.submit!(@cast, principal: @skipsy, audio: bytes, transcript: "hi") }
      end
      assert_equal "the audio is not an mp3", error.message
    end
  end

  test "longer than the guest's max_seconds, or no length at all, is refused" do
    @seconds = 61
    assert_match(/runs 61.0 seconds; Skipsy's are at most 60/, assert_raises(Casts::Invalid) { submit }.message)
    @seconds = 119
    assert_equal "marl", submit(@marley).guest, "a guest without max_seconds gets 120"
    @seconds = 0.0
    assert_match(/no length/, assert_raises(Casts::Invalid) { submit }.message)
  end

  test "audio ffprobe cannot read is refused" do
    Casts::Mixer.define_singleton_method(:probe) { |_path| raise Casts::Mixer::Failed, "ffprobe could not read it" }
    assert_match(/could not be read as an mp3/, assert_raises(Casts::Invalid) { submit }.message)
  end

  test "over 10 MB, or no transcript, is refused; a long transcript is cut" do
    big = MP3 + ("x" * 10.megabytes).b
    error = assert_raises(Casts::Invalid) { as(@skipsy, realm: "personal") { Casts::Segments.submit!(@cast, principal: @skipsy, audio: big, transcript: "hi") } }
    assert_match(/over the 10485760 byte limit/, error.message)
    assert_match(/needs a transcript/, assert_raises(Casts::Invalid) { as(@skipsy, realm: "personal") { Casts::Segments.submit!(@cast, principal: @skipsy, audio: MP3, transcript: " ") } }.message)

    long = as(@skipsy, realm: "personal") { Casts::Segments.submit!(@cast, principal: @skipsy, audio: MP3, transcript: "word " * 2_000) }
    assert_equal 4_000, long.transcript.length
  end

  test "nothing from above the cast's realm goes into it" do
    error = assert_raises(Casts::Invalid) { submit(realm: "intimate") }
    assert_match(/briefing is a personal show, and this request is at intimate/, error.message)
    assert_equal 0, CastSegment.count
  end

  test "a guest's second segment for the edition replaces the first, and its audio" do
    first = submit(edition: "2026-12-15", headline: "first")
    old_key = first.audio_key
    other = MP3 + "again".b
    second = as(@skipsy, realm: "personal") do
      Casts::Segments.submit!(@cast, principal: @skipsy, audio: other, transcript: "Take two.", edition: "2026-12-15")
    end

    assert_equal first.id, second.id
    assert_equal [ "Take two.", nil, other ], [ second.transcript, second.headline, second.clip.bytes ]
    assert_nil AudioClip.lookup(realm: "personal", key: old_key), "the old take's audio is gone"
    assert_equal 1, CastSegment.where(cast_id: @cast.id, edition: "2026-12-15").count
    assert_equal 1, AudioClip.where(kind: "segment").count
  end

  test "one handed over after the edition's episode was made is kept, and says it came late" do
    @cast.episodes.create!(edition: "2026-12-15", title: "Monday", realm: "personal", status: "ready")
    assert_equal "already made", submit(edition: "2026-12-15").episode_state
    @cast.episodes.create!(edition: "2026-12-16", title: "Tuesday", realm: "personal", status: "voicing")
    assert_equal "already made", submit(edition: "2026-12-16").episode_state, "being made counts as made"
    @cast.episodes.create!(edition: "2026-12-17", title: "Wednesday", realm: "personal", status: "failed")
    assert_equal "pending", submit(edition: "2026-12-17").episode_state, "a failed one is made again"
  end

  test "an edition's segments come in the order the cast lists its guests, and only for guests it still lists" do
    submit(@marley, edition: "2026-12-15")
    submit(edition: "2026-12-15")
    submit(edition: "2026-12-16")
    assert_equal %w[skip marl], Casts::Segments.for(@cast, "2026-12-15").map(&:guest)

    @cast.update!(config: @cast.config.merge("guests" => [ GUESTS[1], GUESTS[0] ]))
    assert_equal %w[marl skip], Casts::Segments.for(@cast, "2026-12-15").map(&:guest)

    @cast.update!(config: @cast.config.merge("guests" => [ GUESTS[0] ]))
    assert_equal %w[skip], Casts::Segments.for(@cast, "2026-12-15").map(&:guest)
    assert_equal %w[skip], Casts::Segments.for(@cast, "2026-12-16").map(&:guest)
    assert_empty Casts::Segments.for(@cast, "2026-12-17")
  end

  test "segments go with their edition's pruned episode, and so do ones older than every kept episode" do
    @cast.update!(config: @cast.config.merge("keep" => 1))
    old = submit(edition: "2026-12-01")
    orphan = travel_to(3.days.ago) { submit(edition: "never-made") }
    @cast.episodes.create!(edition: "2026-12-01", title: "Old", realm: "personal", status: "ready", published_at: 2.days.ago)
    @cast.episodes.create!(edition: "2026-12-02", title: "New", realm: "personal", status: "ready", published_at: 1.day.ago)
    kept = submit(edition: "2026-12-02")
    ahead = submit(edition: "2026-12-20")

    assert_equal 1, Casts.prune!(@cast)
    assert_equal [ ahead.id, kept.id ].sort, CastSegment.pluck(:id).sort
    assert_nil AudioClip.lookup(realm: "personal", key: old.audio_key)
    assert_nil AudioClip.lookup(realm: "personal", key: orphan.audio_key)
    assert kept.clip
  end

  test "guests in a cast's config: up to four, each named, with keys of their own" do
    cast = Cast.new(slug: "x", title: "X", realm: "personal")
    assert cast.valid?
    assert_equal [], cast.guests

    cast.config = { "guests" => [ { "key" => "a", "name" => "Pip", "principal" => "pip" } ] }
    refute cast.valid?
    assert_includes cast.errors[:config], "a guest's key may not be a host's"

    cast.config = { "guests" => [ { "key" => "g", "name" => "G", "principal" => "g", "max_seconds" => 301 } ] }
    refute cast.valid?
    assert_includes cast.errors[:config], "guest g's max_seconds is between 10 and 300"

    cast.config = { "guests" => [ { "key" => "g", "name" => "G", "principal" => "g" } ] * 2 }
    assert_includes cast.tap(&:valid?).errors[:config], "guests need different keys"

    cast.config = { "guests" => (1..5).map { |n| { "key" => "g#{n}", "name" => "G", "principal" => "g" } } }
    assert_match(/up to four/, cast.tap(&:valid?).errors[:config].join)

    cast.config = { "guests" => [ { "key" => "g", "principal" => "g" } ] }
    assert_includes cast.tap(&:valid?).errors[:config], "guest g needs name"

    cast.config = { "guests" => [ { "key" => "g", "name" => "G", "principal" => "g" } ] }
    assert cast.valid?
    assert_equal({ "key" => "g", "name" => "G", "principal" => "g", "max_seconds" => 120 }, cast.guest("g"))
    assert_nil cast.guest("nope")
  end
end
