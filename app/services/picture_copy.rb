# A copy of a picture fit to leave the house: what a door posts somewhere
# else (Discord, today). Always made anew, never the bytes hob holds: an
# upright sRGB JPEG with no metadata, so the file says nothing about where it
# came from, and one that would not decode as a picture is never handed out.
# An animation becomes its first frame.
#
# The kind is read from the first bytes, whatever the blob is labelled, and
# the work is done as Gateway::ModelImage does its own: libvips in a process
# apart, on the decoders it trusts with strangers' files.
module PictureCopy
  # Four to a message stay under the 10 MB Discord takes from a bot.
  MAX_BYTES = 2_400_000
  # [longest side, JPEG quality], tried in turn until one is small enough.
  SIZES = [ [ 2560, 90 ], [ 2048, 85 ], [ 1536, 80 ], [ 1024, 70 ] ].freeze
  MEDIA_TYPE = "image/jpeg".freeze

  module_function

  # -> JPEG bytes, at most MAX_BYTES. Raises Gateway::Invalid.
  def of(bytes)
    raise Gateway::Invalid, "that is not a picture" unless Shells::IMAGE_MAGIC.any? { |_, matches| matches.call(bytes) }

    Dir.mktmpdir("picture-copy") do |dir|
      source = File.join(dir, "source")
      File.binwrite(source, bytes)
      width, height = Gateway::ModelImage.dimensions(source)
      raise Gateway::Invalid, "that picture could not be read" if width.nil?
      raise Gateway::Invalid, "that picture is #{width}x#{height}, too many pixels to read" if width * height > Gateway::ModelImage::MAX_PIXELS

      SIZES.each_with_index do |(edge, quality), i|
        made = jpeg(source, File.join(dir, "#{i}.jpg"), edge: edge, quality: quality)
        return made if made.bytesize <= MAX_BYTES
      end
      raise Gateway::Invalid, "that picture is too large to send, even made smaller"
    end
  end

  def jpeg(source, target, edge:, quality:)
    out, status = Gateway::ModelImage.run("vips", "thumbnail", source, "#{target}[Q=#{quality},background=255,strip]", edge.to_s,
                                          "--height", edge.to_s, "--size", "down", "--export-profile", "srgb")
    return File.binread(target) if status.success? && File.size?(target)

    Rails.logger.warn("picture copy: vips: #{out.to_s.scrub.truncate(300)}")
    raise Gateway::Invalid, "that picture could not be read"
  end
end
