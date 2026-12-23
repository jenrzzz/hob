require "test_helper"

class ModelImageTest < ActiveSupport::TestCase
  setup { Gateway::ModelImage::CACHE.clear }

  # A real image made by vips: noise, so a big one is big in bytes too.
  def picture(width, height, suffix)
    Dir.mktmpdir do |dir|
      vips = ->(*args) { system("vips", *args, exception: true) }
      vips.("gaussnoise", "#{dir}/n.v", width.to_s, height.to_s, "--mean", "128", "--sigma", "60")
      vips.("cast", "#{dir}/n.v", "#{dir}/u.v", "uchar")
      vips.("bandjoin", "#{dir}/u.v #{dir}/u.v #{dir}/u.v", "#{dir}/out#{suffix}")
      File.binread("#{dir}/out#{suffix}")
    end
  end

  def size_of(bytes)
    Tempfile.create("size", binmode: true) do |f|
      f.write(bytes)
      f.flush
      Gateway::ModelImage.dimensions(f.path)
    end
  end

  test "an image a provider takes goes as it is" do
    png = picture(300, 200, ".png")
    assert_equal [ png, "image/png" ], Gateway::ModelImage.for(png, "image/png")
  end

  test "a retina screenshot past the providers' limit is kept whole and sent small" do
    png = picture(3456, 2234, ".png")
    assert_operator png.bytesize, :>, Gateway::ModelImage::MAX_BYTES

    _, attachments = Clearance.with("personal") do
      Attachments.ingest([ { type: "image", media_type: "image/png", data: Base64.strict_encode64(png) } ], realm: "personal")
    end
    assert_equal [ png.bytesize, "image/png" ], attachments.first.values_at("size", "media_type")

    sent = Clearance.with("personal") { Gateway::Transport.new.send(:attachments_for, { "attachments" => attachments }) }.first
    assert_equal "image/jpeg", sent.mime_type
    bytes = sent.source.string
    assert_operator bytes.bytesize, :<=, Gateway::ModelImage::MAX_BYTES
    assert_equal [ 2576, 1665 ], size_of(bytes)
  end

  test "too many pixels in a small file, and a kind no provider takes, are converted too" do
    long, type = Gateway::ModelImage.for(picture(100, 9000, ".jpg"), "image/jpeg")
    assert_equal [ "image/jpeg", 2576 ], [ type, size_of(long).last ]

    tiff, type = Gateway::ModelImage.for(picture(300, 200, ".tif"), "image/tiff")
    assert_equal [ "image/jpeg", [ 300, 200 ] ], [ type, size_of(tiff) ]
  end

  test "an image that must be converted and cannot be is refused on the way in" do
    junk = Base64.strict_encode64("not a picture")
    error = assert_raises(Gateway::Invalid) do
      Clearance.with("personal") { Attachments.ingest([ { type: "image", media_type: "image/heic", data: junk } ], realm: "personal") }
    end
    assert_match(/could not be read as image\/heic/, error.message)
  end
end
