require "open3"

module Gateway
  # The copy of an image a model is sent. hob keeps what it was given, whole
  # (Blob, up to Blob::MAX_BYTES, in any of Blob::MEDIA_TYPES); providers take
  # only the NATIVE kinds, refuse a file past a few MB or a side past a few
  # thousand pixels, and scale down whatever is past MAX_EDGE before looking
  # at it. So an image that already fits goes as it is, byte for byte, and any
  # other goes as a JPEG no larger than a model would have seen anyway.
  #
  # The work is libvips' command line in a process of its own: a hostile or
  # broken file costs that process, not the server.
  module ModelImage
    class Unreadable < Invalid; end

    NATIVE = %w[image/png image/jpeg image/gif image/webp].freeze
    MAX_BYTES = 5 * 1024 * 1024
    MAX_EDGE = 2576
    MAX_PIXELS = 200_000_000 # past this a small file is a decompression bomb, not a picture
    QUALITY = 90
    TIMEOUT = 30
    # Only the decoders libvips calls safe on files from strangers.
    ENVIRONMENT = { "VIPS_BLOCK_UNTRUSTED" => "1", "VIPS_WARNING" => "0" }.freeze

    # Every round of every turn sends the conversation's images again.
    # Kept in this process only: these bytes are realm-bearing, and callers
    # reach them through a Blob they could already read.
    CACHE = ActiveSupport::Cache::MemoryStore.new(size: 64.megabytes)

    module_function

    # -> [bytes, media_type]. Raises Unreadable when the image has to be
    # converted and cannot be.
    def for(bytes, media_type, digest: Blob.digest_of(bytes))
      CACHE.fetch([ digest, media_type ]) { convert(bytes, media_type) || :as_is }
           .then { |made| made == :as_is ? [ bytes, media_type ] : [ made, "image/jpeg" ] }
    end

    # -> JPEG bytes, or nil when the image can go as it is.
    def convert(bytes, media_type)
      sendable = NATIVE.include?(media_type) && bytes.bytesize <= MAX_BYTES
      Dir.mktmpdir("model-image") do |dir|
        source = File.join(dir, "source")
        File.binwrite(source, bytes)
        width, height = dimensions(source)
        if width.nil?
          # Not ours to judge when a provider may still read it.
          return nil if sendable

          raise Unreadable, "the image could not be read as #{media_type}"
        end
        return nil if sendable && [ width, height ].max <= MAX_EDGE
        raise Unreadable, "the image is #{width}x#{height}, too many pixels to read" if width * height > MAX_PIXELS

        shrink(source, File.join(dir, "small.jpg"))
      end
    end

    def dimensions(source)
      sizes = %w[width height].map do |field|
        out, status = run("vipsheader", "-f", field, source)
        return nil unless status.success?

        out.to_i
      end
      sizes if sizes.all?(&:positive?)
    end

    # Upright by its EXIF, in sRGB, on white where it was transparent, and
    # without its metadata.
    def shrink(source, target)
      out, status = run("vips", "thumbnail", source, "#{target}[Q=#{QUALITY},background=255,strip]", MAX_EDGE.to_s,
                        "--height", MAX_EDGE.to_s, "--size", "down", "--export-profile", "srgb")
      unless status.success? && File.size?(target)
        Rails.logger.warn("model image: vips: #{out.to_s.scrub.truncate(300)}")
        raise Unreadable, "the image could not be converted for the model"
      end
      made = File.binread(target)
      raise Unreadable, "the image is still #{made.bytesize} bytes after shrinking" if made.bytesize > MAX_BYTES

      made
    end

    def run(*command)
      Open3.capture2e(ENVIRONMENT, "timeout", "-k", "2", TIMEOUT.to_s, *command)
    end
  end
end
