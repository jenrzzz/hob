require "test_helper"

# The Ethereum pieces a burn is built from. Vectors were checked against
# ethers.js 6: the hashes, the address, and a transaction it decoded to the
# right sender and fields.
class EvmTest < ActiveSupport::TestCase
  KEY = "0x4c0883a69102937d6231471b5dbb6204fe5129617082792ae468d01a3f362318".freeze
  ADDRESS = "0x2c7536E3605D9C16a7a3D7b1898e529396a65c23".freeze
  # transfer(0x…dEaD, 25 USDC) on Base, nonce 7, from KEY.
  SIGNING_HASH = "96aa32c95b0ab7c507444f37da67ff1c7c113f87091c15913cb882ecb44e7bd8".freeze
  SIGNATURE = [ 1, 0x1ccc7f485503b4e7ce3f5c36b3141b6292581f8e291dcc68b80995705862f33a,
                0x20e77fd632532dcbbfee4808785a96da10c1a62aa34105c39bfe44cdeca7c773 ].freeze
  RAW = "0x02f8b082210507830f42408401c9c38082fde894833589fcd6edb6e08f4c7c32d4f71b54bda0291380b844a9059cbb0000000000000000" \
        "00000000000000000000000000000000000000000000dead00000000000000000000000000000000000000000000000000000000017d7840" \
        "c001a01ccc7f485503b4e7ce3f5c36b3141b6292581f8e291dcc68b80995705862f33aa020e77fd632532dcbbfee4808785a96da10c1a62aa" \
        "34105c39bfe44cdeca7c773".freeze
  TX_HASH = "0x76acba608ae5d61f13d21faecc859077319f321b5ced15ec5865194c7040af03".freeze

  def transfer
    Evm::Transaction.erc20_transfer(token: Intentions::Burn::TOKEN, to: Intentions::Burn::DEAD, amount: 25_000_000,
                                    chain_id: 8453, nonce: 7, max_priority_fee: 1_000_000, max_fee: 30_000_000, gas: 65_000)
  end

  test "keccak-256 is Ethereum's, across the block boundary" do
    assert_equal "c5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470", Evm::Keccak.hexdigest("")
    assert_equal "4e03657aea45a94fc7d47ba826c8d667c0d1e6e33a64a036ec44f58fa12d6c45", Evm::Keccak.hexdigest("abc")
    assert_equal "34367dc248bbd832f4e3e69dfaac2f92638bd0bbd18f2912ba4ef454919cf446", Evm::Keccak.hexdigest("a" * 135)
    assert_equal "a6c4d403279fe3e0af03729caada8374b5ca54d8065329a3ebcaeb4b60aa386e", Evm::Keccak.hexdigest("a" * 136)
    assert_equal "5b7e0e47a96f32a88b4f14ca177982790807c40e1a105742ba0fc1babe1ef826", Evm::Keccak.hexdigest("a" * 300)
  end

  test "rlp encodes strings, integers and lists" do
    hex = ->(item) { Evm::Rlp.encode(item).unpack1("H*") }
    assert_equal "83646f67", hex.("dog")
    assert_equal "c88363617483646f67", hex.([ "cat", "dog" ])
    assert_equal [ "80", "80", "0f", "820400", "c0" ], [ hex.(""), hex.(0), hex.(15), hex.(1024), hex.([]) ]
    assert_equal "b838#{'61' * 56}", hex.("a" * 56)
  end

  test "a key knows its checksummed address, and signs so the address can be recovered" do
    key = Evm::Key.new(KEY)
    assert_equal ADDRESS, key.address
    assert_equal ADDRESS, Evm.checksum(ADDRESS.downcase)

    digest = Evm::Keccak.digest("a stake")
    ours = Evm::Key.recover([ SIGNING_HASH ].pack("H*"), *SIGNATURE)
    5.times do
      id, r, s = key.sign(digest)
      assert_operator s, :<=, Evm::Key::HALF_ORDER.to_i
      assert_equal ours, Evm::Key.recover(digest, id, r, s)
      refute_equal ours, Evm::Key.recover(digest, 1 - id, r, s)
    end
    assert_raises(ArgumentError) { Evm::Key.new("0x1234") }
    assert_raises(ArgumentError) { Evm::Key.new("00" * 32) }
  end

  test "a transfer is signed into the bytes ethers decodes" do
    key = Evm::Key.new(KEY)
    digests = []
    key.define_singleton_method(:sign) do |digest|
      digests << digest.unpack1("H*")
      SIGNATURE
    end
    signed = transfer.sign!(key)

    assert_equal [ SIGNING_HASH ], digests
    assert_equal [ RAW, TX_HASH ], [ signed.raw_hex, signed.hash ]
    public = Evm::Key.recover([ SIGNING_HASH ].pack("H*"), *SIGNATURE)
    assert_equal ADDRESS, Evm.checksum("0x#{Evm::Keccak.digest(public.to_octet_string(:uncompressed)[1..]).byteslice(12, 20).unpack1('H*')}")
  end
end
