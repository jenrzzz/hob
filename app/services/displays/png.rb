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
    # for the panel, undone here. A frame that is already a PNG and was not
    # turned is returned as it is; a turned one is read and written again
    # (limner's PNGs only: no row filters, at most 4 bits a pixel).
    def upright(bytes, rotate: 0)
      bytes = bytes.b
      if bytes.start_with?(SIGNATURE)
        return bytes if rotate.to_i.zero?

        read = png_cells(bytes) or return bytes
        grid, depth, type, palette = read
        return encode(turned(grid, rotate), depth, type: type, palette: palette)
      end

      grid, depth = cells(bytes)
      encode(turned(grid, rotate), depth)
    end

    def turned(grid, rotate)
      case rotate
      when 90 then grid.transpose.reverse
      when 180 then grid.reverse.map(&:reverse)
      when 270 then grid.transpose.map(&:reverse)
      else grid
      end
    end

    # -> [rows of cells, depth, colour type, PLTE bytes or nil], or nil for a
    # PNG this cannot read: one with filtered rows, or more than 4 bits a pixel.
    def png_cells(bytes)
      at = SIGNATURE.bytesize
      header = palette = nil
      data = "".b
      while at + 8 <= bytes.bytesize
        size, type = bytes.byteslice(at, 8).unpack("Na4")
        body = bytes.byteslice(at + 8, size)
        case type
        when "IHDR" then header = body.unpack("NNC5")
        when "PLTE" then palette = body
        when "IDAT" then data << body
        end
        at += size + 12
      end
      width, height, depth, type, _, _, interlace = header
      return nil unless header && [ 1, 2, 4 ].include?(depth) && [ 0, 3 ].include?(type) && interlace.zero?

      raw = Zlib::Inflate.inflate(data)
      stride = (width * depth + 7) / 8 + 1
      pattern = /.{#{depth}}/
      grid = Array.new(height) do |y|
        return nil unless raw.getbyte(y * stride).zero?

        raw.byteslice(y * stride + 1, stride - 1).unpack1("B*")[0, width * depth].scan(pattern)
      end
      [ grid, depth, type, palette ]
    rescue Zlib::Error
      nil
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

    # A white panel, 1-bit, for a device that takes no BMP.
    def blank(width, height)
      raw = ("\x00".b + "\xFF".b * ((width + 7) / 8)) * height
      SIGNATURE + chunk("IHDR", [ width, height, 1, 0, 0, 0, 0 ].pack("NNC5")) + chunk("IDAT", Zlib::Deflate.deflate(raw)) + chunk("IEND", "".b)
    end

    def encode(grid, depth, type: 0, palette: nil)
      raw = grid.map { |row| "\x00".b + [ row.join ].pack("B*") }.join
      header = [ grid.first.size, grid.size, depth, type, 0, 0, 0 ].pack("NNC5")
      SIGNATURE + chunk("IHDR", header) + (palette ? chunk("PLTE", palette) : "".b) + chunk("IDAT", Zlib::Deflate.deflate(raw)) + chunk("IEND", "".b)
    end

    def chunk(type, data)
      [ data.bytesize ].pack("N") + type.b + data + [ Zlib.crc32(type.b + data) ].pack("N")
    end
  end
end
