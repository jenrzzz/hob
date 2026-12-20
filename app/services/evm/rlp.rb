module Evm
  # Recursive length prefix, the encoding a transaction is signed and sent
  # in. Integers are big-endian with no leading zeros (zero is empty);
  # strings are binary; arrays nest.
  module Rlp
    module_function

    def encode(item)
      case item
      when Array
        body = item.map { |inner| encode(inner) }.join.b
        prefix(body.bytesize, 0xc0) + body
      when Integer
        raise ArgumentError, "RLP cannot encode a negative integer" if item.negative?

        encode(integer_bytes(item))
      when String
        bytes = item.b
        return bytes if bytes.bytesize == 1 && bytes.getbyte(0) < 0x80

        prefix(bytes.bytesize, 0x80) + bytes
      else
        raise ArgumentError, "RLP cannot encode #{item.class}"
      end
    end

    def integer_bytes(value)
      return "".b if value.zero?

      hex = value.to_s(16)
      [ hex.rjust(hex.length + (hex.length % 2), "0") ].pack("H*")
    end

    def prefix(length, offset)
      return (offset + length).chr.b if length < 56

      size = integer_bytes(length)
      (offset + 55 + size.bytesize).chr.b + size
    end
  end
end
