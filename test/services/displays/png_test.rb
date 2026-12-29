require "test_helper"

# Displays::Png: a panel's frame, turned upright and written as a PNG.
class DisplaysPngTest < ActiveSupport::TestCase
  # A 1-bit BMP from rows of "0" (black) and "1" (white), top row first.
  def bmp(rows, depth: 1)
    width = rows.first.size / depth
    stride = (width * depth + 31) / 32 * 4
    pixels = rows.reverse.map { |row| [ row ].pack("B*").ljust(stride, "\x00".b) }.join
    palette = (depth == 1 ? [ 0, 255 ] : [ 0, 85, 170, 255 ]).flat_map { |v| [ v, v, v, 0 ] }.pack("C*")
    offset = 14 + 40 + palette.bytesize
    [ "BM", offset + pixels.bytesize, 0, 0, offset ].pack("a2Vvvl<") +
      [ 40, width, rows.size, 1, depth, 0, pixels.bytesize, 2835, 2835, 0, 0 ].pack("Vl<l<vvVVl<l<VV") + palette + pixels
  end

  # A PNG back to rows of bits.
  def rows(png)
    assert png.start_with?(Displays::Png::SIGNATURE)
    width, height, depth, colour = png.byteslice(16, 10).unpack("NNCC")
    assert_equal 0, colour, "greyscale"
    length = png.byteslice(33, 4).unpack1("N")
    raw = Zlib::Inflate.inflate(png.byteslice(41, length))
    stride = (width * depth + 7) / 8 + 1
    Array.new(height) { |y| raw.byteslice(y * stride + 1, stride - 1).unpack1("B*")[0, width * depth] }
  end

  UPRIGHT = %w[100 000].freeze # one white pixel, top left, three wide and two high

  test "an upright frame keeps its pixels" do
    assert_equal UPRIGHT, rows(Displays::Png.upright(bmp(UPRIGHT)))
  end

  test "a frame turned for its panel is turned back" do
    # limner turns the picture clockwise by the display's `rotate`.
    assert_equal UPRIGHT, rows(Displays::Png.upright(bmp(%w[01 00 00]), rotate: 90))
    assert_equal UPRIGHT, rows(Displays::Png.upright(bmp(%w[000 001]), rotate: 180))
    assert_equal UPRIGHT, rows(Displays::Png.upright(bmp(%w[00 00 10]), rotate: 270))
  end

  test "two bits a pixel stay two bits" do
    grey = %w[0001 1011]
    assert_equal grey, rows(Displays::Png.upright(bmp(grey, depth: 2)))
    assert_equal %w[0111 0010], rows(Displays::Png.upright(bmp(grey, depth: 2), rotate: 90)), "turned a quarter back, pixel by pixel"
  end

  test "the blank panel is white, and what is not a frame is refused" do
    assert_equal [ "1" * 800 ] * 480, rows(Displays::Png.upright(Displays::Bmp.blank(800, 480)))
    assert_raises(Displays::Unavailable) { Displays::Png.upright("not an image") }
  end
end
