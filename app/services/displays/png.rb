require "zlib"

module Displays
  # A frame as a person looks at it (the admin pages, the companion app): the
  # panel's own picture, a 1- or 2-bit BMP rotated the way the panel hangs,
  # turned back upright and written as a greyscale PNG of the same depth,
  # which every browser and phone draws.
  module Png
    SIGNATURE = "\x89PNG\r\n\x1A\n".b

    module_function

    # `rotate` is the display's: how far clockwise limner turned the picture
    # for the panel, undone here. A frame that is already a PNG is returned
    # as it is.
    def upright(bytes, rotate: 0)
      bytes = bytes.b
      return bytes if bytes.start_with?(SIGNATURE)

      grid, depth = cells(bytes)
      grid = case rotate
      when 90 then grid.transpose.reverse
      when 180 then grid.reverse.map(&:reverse)
      when 270 then grid.transpose.map(&:reverse)
      else grid
      end
      encode(grid, depth)
    end

    # -> [rows of cells, top row first, each cell a string of `depth` bits (0 is black)], depth
    def cells(bytes)
      raise Displays::Unavailable, "the frame is not a BMP" unless bytes.start_with?("BM") && bytes.bytesize > 54

      offset = bytes.byteslice(10, 4).unpack1("V")
      header = bytes.byteslice(14, 4).unpack1("V")
      width, height = bytes.byteslice(18, 8).unpack("l<l<")
      depth = bytes.byteslice(28, 2).unpack1("v")
      raise Displays::Unavailable, "the frame is a #{depth}-bit BMP, not 1 or 2" unless [ 1, 2 ].include?(depth) && width.positive? && height != 0

      stride = (width * depth + 31) / 32 * 4
      raise Displays::Unavailable, "the frame is cut short" if bytes.bytesize < offset + stride * height.abs

      rows = Array.new(height.abs) { |y| bytes.byteslice(offset + y * stride, stride).unpack1("B*")[0, width * depth] }
      rows.reverse! if height.positive? # bottom-up, as BMPs usually are
      # A palette that runs white to black is the same picture with its bits turned over.
      palette = bytes.byteslice(14 + header, 4 * (1 << depth)).to_s.bytes.each_slice(4).map(&:first)
      rows.each { |row| row.tr!("01", "10") } if palette.size > 1 && palette.first > palette.last
      [ rows.map { |row| depth == 1 ? row.chars : row.scan(/../) }, depth ]
    end

    def encode(grid, depth)
      raw = grid.map { |row| "\x00".b + [ row.join ].pack("B*") }.join
      header = [ grid.first.size, grid.size, depth, 0, 0, 0, 0 ].pack("NNC5")
      SIGNATURE + chunk("IHDR", header) + chunk("IDAT", Zlib::Deflate.deflate(raw)) + chunk("IEND", "".b)
    end

    def chunk(type, data)
      [ data.bytesize ].pack("N") + type.b + data + [ Zlib.crc32(type.b + data) ].pack("N")
    end
  end
end
