module Evm
  # An EIP-1559 (type 2) transaction, signed. `raw` is what is broadcast;
  # `hash` is its id on chain, known before it is sent, so hob can write
  # down what it is about to do before doing it.
  class Transaction
    TYPE = 2
    FIELDS = %i[chain_id nonce max_priority_fee max_fee gas to value data].freeze

    attr_reader(*FIELDS, :raw, :hash)

    def initialize(chain_id:, nonce:, max_priority_fee:, max_fee:, gas:, to:, value: 0, data: "")
      raise ArgumentError, "to must be an address" unless Evm.address?(to)

      @chain_id = chain_id
      @nonce = nonce
      @max_priority_fee = max_priority_fee
      @max_fee = max_fee
      @gas = gas
      @to = to
      @value = value
      @data = data.b
    end

    # ERC-20 `transfer(to, amount)`, sent to the token's contract.
    def self.erc20_transfer(token:, to:, amount:, **fields)
      raise ArgumentError, "to must be an address" unless Evm.address?(to)
      raise ArgumentError, "amount must be a positive whole number of the token's units" unless amount.is_a?(Integer) && amount.positive?

      new(to: token, data: Evm.bytes("a9059cbb") + word(Evm.bytes(to)) + word(Rlp.integer_bytes(amount)), **fields)
    end

    def self.word(bytes)
      ("\x00".b * (32 - bytes.bytesize)) + bytes
    end

    def sign!(key)
      id, r, s = key.sign(Keccak.digest(TYPE.chr.b + Rlp.encode(payload)))
      @raw = TYPE.chr.b + Rlp.encode(payload + [ id, r, s ])
      @hash = Evm.hex(Keccak.digest(@raw))
      self
    end

    def raw_hex
      Evm.hex(raw)
    end

    private

    # [chainId, nonce, maxPriorityFeePerGas, maxFeePerGas, gasLimit, to, value, data, accessList]
    def payload
      [ chain_id, nonce, max_priority_fee, max_fee, gas, Evm.bytes(to), value, data, [] ]
    end
  end
end
