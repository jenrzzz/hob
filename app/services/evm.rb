# Just enough of Ethereum for hob to send one token transfer and watch it
# land (INTENTIONS.md, "Burning it"): Keccak, RLP, a secp256k1 key, an
# EIP-1559 transaction, and a JSON-RPC client.
module Evm
  class Error < StandardError; end

  module_function

  # EIP-55 mixed-case address.
  def checksum(address)
    hex = address.to_s.downcase.delete_prefix("0x")
    raise ArgumentError, "an address is 40 hex digits" unless hex.match?(/\A\h{40}\z/)

    hash = Keccak.hexdigest(hex)
    "0x" + hex.chars.each_with_index.map { |char, i| hash[i].to_i(16) >= 8 ? char.upcase : char }.join
  end

  def address?(value)
    value.to_s.match?(/\A0x\h{40}\z/)
  end

  # 0x-prefixed hex for an integer, as JSON-RPC wants a quantity.
  def quantity(value)
    "0x#{value.to_i.to_s(16)}"
  end

  def bytes(hex)
    [ hex.to_s.delete_prefix("0x") ].pack("H*")
  end

  def hex(bytes)
    "0x#{bytes.unpack1('H*')}"
  end
end
