module Displays
  # The one image hob draws itself: a blank white 1-bit BMP at a panel's
  # size, for a device that wakes before limner has drawn anything for it.
  # A TRMNL needs some image_url; this is what it gets, with a short sleep.
  module Bmp
    module_function

    # Bottom-up rows, each padded to four bytes; palette black then white.
    def blank(width, height)
      row = ((width + 31) / 32) * 4
      pixels = ("\xFF".b * row) * height
      offset = 14 + 40 + 8
      header = [ "BM", offset + pixels.bytesize, 0, 0, offset ].pack("a2Vvvl<")
      info = [ 40, width, height, 1, 1, 0, pixels.bytesize, 2835, 2835, 2, 2 ].pack("Vl<l<vvVVl<l<VV")
      palette = [ 0, 0, 0, 0, 255, 255, 255, 0 ].pack("C8")
      header + info + palette + pixels
    end
  end
end
