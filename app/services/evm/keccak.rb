module Evm
  # Keccak-256 as Ethereum uses it: the original Keccak padding (0x01), not
  # SHA3-256's (0x06). OpenSSL before 3.2 has no Keccak, and the gems that
  # do bring a C library the image does not have; a burn hashes a few
  # hundred bytes, so plain Ruby is fast enough.
  module Keccak
    RATE = 136 # bytes: 1600 bits of state less 2 * 256 of capacity
    MASK = (1 << 64) - 1
    ROUND_CONSTANTS = [
      0x0000000000000001, 0x0000000000008082, 0x800000000000808a, 0x8000000080008000,
      0x000000000000808b, 0x0000000080000001, 0x8000000080008081, 0x8000000000008009,
      0x000000000000008a, 0x0000000000000088, 0x0000000080008009, 0x000000008000000a,
      0x000000008000808b, 0x800000000000008b, 0x8000000000008089, 0x8000000000008003,
      0x8000000000008002, 0x8000000000000080, 0x000000000000800a, 0x800000008000000a,
      0x8000000080008081, 0x8000000000008080, 0x0000000080000001, 0x8000000080008008
    ].freeze
    # Rotation for lane x + 5y.
    ROTATIONS = [
      0, 1, 62, 28, 27,
      36, 44, 6, 55, 20,
      3, 10, 43, 25, 39,
      41, 45, 15, 21, 8,
      18, 2, 61, 56, 14
    ].freeze

    module_function

    # -> 32 bytes, binary
    def digest(data)
      message = data.to_s.b
      padded = message + "\x01".b + ("\x00".b * ((RATE - 1 - (message.bytesize % RATE)) % RATE))
      padded.setbyte(padded.bytesize - 1, padded.getbyte(padded.bytesize - 1) | 0x80)

      state = Array.new(25, 0)
      padded.bytes.each_slice(RATE) do |block|
        block.each_slice(8).with_index { |lane, i| state[i] ^= lane.each_with_index.sum { |byte, j| byte << (8 * j) } }
        permute(state)
      end
      state.first(4).pack("Q<4")
    end

    def hexdigest(data)
      digest(data).unpack1("H*")
    end

    def permute(a)
      ROUND_CONSTANTS.each do |constant|
        # theta
        c = Array.new(5) { |x| a[x] ^ a[x + 5] ^ a[x + 10] ^ a[x + 15] ^ a[x + 20] }
        d = Array.new(5) { |x| c[(x + 4) % 5] ^ rotate(c[(x + 1) % 5], 1) }
        25.times { |i| a[i] ^= d[i % 5] }
        # rho and pi
        b = Array.new(25, 0)
        25.times do |i|
          x = i % 5
          y = i / 5
          b[y + 5 * ((2 * x + 3 * y) % 5)] = rotate(a[i], ROTATIONS[i])
        end
        # chi
        25.times do |i|
          x = i % 5
          row = i - x
          a[i] = b[i] ^ (~b[row + (x + 1) % 5] & b[row + (x + 2) % 5] & MASK)
        end
        # iota
        a[0] ^= constant
      end
      a
    end

    def rotate(lane, n)
      n.zero? ? lane : ((lane << n) | (lane >> (64 - n))) & MASK
    end
  end
end
