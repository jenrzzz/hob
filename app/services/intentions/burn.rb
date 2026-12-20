module Intentions
  # The last resort for a stake no form would take (INTENTIONS.md, "Burning
  # it"): hob sends the amount in USDC on Base from a wallet kept for this to
  # the dead address, where nobody can ever spend it. No agent and no page
  # is involved, so a form that changed is never what lets the person off.
  #
  # Armed by HOB_STAKE_BURN_KEY (the wallet's private key; the wallet holds
  # USDC and a little ETH for gas). HOB_STAKE_BURN_RPC names the node, by
  # default Base's own public one.
  #
  # A burn is written down, signed transaction and all, before it is sent,
  # and from then on it is only ever sent again as it is: the same nonce, so
  # it can land once at most. The sweep watches it until it lands (`burned`),
  # the chain rejects it, or its nonce is taken by something else
  # (`defaulted`, with the person told why).
  module Burn
    CHAIN_ID = 8453 # Base
    TOKEN = "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913".freeze # USDC on Base
    DECIMALS = 6
    DEAD = "0x000000000000000000000000000000000000dEaD".freeze
    CURRENCY = "USD".freeze # a USDC is a dollar; a stake in anything else is not burned
    DEFAULT_RPC = "https://mainnet.base.org".freeze
    EXPLORER = "https://basescan.org/tx/".freeze
    RECIPIENT = "burn".freeze # stake_recipient on a burned verdict
    # A node that cannot be reached is tried again each sweep for this long
    # after the stake's forms ran out; then the stake is defaulted.
    PATIENCE = 1.day
    GAS_HEADROOM = 1.25

    mattr_accessor :node # an Evm::Rpc, or a stand-in in tests

    module_function

    def key
      hex = ENV["HOB_STAKE_BURN_KEY"].presence or return nil
      Evm::Key.new(hex)
    rescue ArgumentError => e
      Rails.logger.error("stakes: HOB_STAKE_BURN_KEY is not a usable key (#{e.message})")
      nil
    end

    def armed?
      key.present?
    end

    def rpc
      node || Evm::Rpc.new(ENV["HOB_STAKE_BURN_RPC"].presence || DEFAULT_RPC)
    end

    def units(amount)
      (amount.to_d * (10**DECIMALS)).to_i
    end

    # What the wallet holds: { address, usdc, eth } or { address, error }.
    def wallet
      held = key or return nil
      node = rpc
      { "address" => held.address, "usdc" => usdc_balance(node, held.address).to_d / (10**DECIMALS),
        "eth" => node.integer("eth_getBalance", held.address, "latest").to_d / (10**18) }
    rescue Evm::Error => e
      { "address" => held.address, "error" => e.message }
    end

    # Called by the sweep when a stake's forms have run out. Burns it, or
    # says why it could not be: -> :burning, :waiting (the node is out of
    # reach; try again next sweep), or the reason it is defaulted.
    def start!(verdict, spent:, cap:, now: Time.current)
      return "nothing armed to burn it (HOB_STAKE_BURN_KEY is not set)" unless armed?
      return "it is in #{verdict.terms['currency']}, and only a stake in #{CURRENCY} can be burned" unless verdict.terms["currency"] == CURRENCY
      if spent + verdict.stake_owed > cap
        return "burning it would pass the weekly cap of #{Intentions.number(cap)} (#{Intentions.number(spent)} spent in the last 7 days)"
      end

      held = key
      node = rpc
      amount = units(verdict.stake_owed)
      chain = node.integer("eth_chainId")
      return "the node at HOB_STAKE_BURN_RPC is on chain #{chain}, not Base (#{CHAIN_ID})" unless chain == CHAIN_ID
      return "the token at #{TOKEN} does not report #{DECIMALS} decimals" unless node.read(TOKEN, Evm.bytes("313ce567")) == DECIMALS

      balance = usdc_balance(node, held.address)
      if balance < amount
        return "the burn wallet #{held.address} holds #{Intentions.number(balance.to_d / (10**DECIMALS))} USDC, " \
               "short of #{Intentions.number(verdict.stake_owed)}"
      end

      transaction = sign(node, held, amount, nonce(node, held.address))
      eth = node.integer("eth_getBalance", held.address, "latest")
      if eth < transaction.gas * transaction.max_fee
        return "the burn wallet #{held.address} holds too little ETH to pay for gas"
      end

      verdict.update!(stake_state: "burning", stake_recipient: RECIPIENT,
                      stake_receipt: { "tx" => transaction.hash, "raw" => transaction.raw_hex, "nonce" => transaction.nonce,
                                       "from" => held.address, "units" => amount, "at" => now.utc.iso8601 })
      broadcast(node, verdict)
      :burning
    rescue Evm::Error => e
      Rails.logger.warn("stakes: could not burn verdict #{verdict.id}: #{e.message}")
      verdict.update!(stake_attempts: verdict.stake_attempts + [ { "at" => now.utc.iso8601, "recipient" => RECIPIENT, "by" => "hob", "error" => e.message } ])
      :waiting
    end

    # Each sweep, for a burn that is out: -> :burned, :waiting, or the reason
    # it failed.
    def check!(verdict)
      node = rpc
      tx = verdict.stake_receipt["tx"]
      # The nonce first: if it is taken and the receipt is still not there,
      # it was not this transaction that took it.
      taken = node.integer("eth_getTransactionCount", verdict.stake_receipt["from"], "latest") > verdict.stake_receipt["nonce"].to_i
      receipt = node.call("eth_getTransactionReceipt", tx)
      if receipt
        return :burned if receipt["status"] == "0x1"

        return "the chain rejected the transfer (#{EXPLORER}#{tx})"
      end
      return "another transaction from the burn wallet took its place (nonce #{verdict.stake_receipt['nonce']})" if taken

      broadcast(node, verdict)
      :waiting
    rescue Evm::Error => e
      Rails.logger.warn("stakes: could not check the burn of verdict #{verdict.id}: #{e.message}")
      :waiting
    end

    def link(verdict)
      "#{EXPLORER}#{verdict.stake_receipt['tx']}"
    end

    # -- private -----------------------------------------------------------------

    def usdc_balance(node, address)
      node.read(TOKEN, Evm.bytes("70a08231") + Evm::Transaction.word(Evm.bytes(address)))
    end

    # The wallet's next nonce, past any burn hob has signed and not yet
    # seen land: two burns in one sweep must not share one.
    def nonce(node, address)
      pending = node.integer("eth_getTransactionCount", address, "pending")
      signed = IntentionVerdict.where(stake_state: "burning").filter_map { |v| v.stake_receipt["nonce"]&.to_i if v.stake_receipt["from"] == address }
      [ pending, *signed.map(&:succ) ].max
    end

    def sign(node, held, amount, nonce)
      draft = { token: TOKEN, to: DEAD, amount: amount, chain_id: CHAIN_ID, nonce: nonce }
      probe = Evm::Transaction.erc20_transfer(**draft, max_priority_fee: 0, max_fee: 0, gas: 0)
      gas = (node.integer("eth_estimateGas", { from: held.address, to: TOKEN, data: Evm.hex(probe.data) }) * GAS_HEADROOM).ceil
      tip = node.integer("eth_maxPriorityFeePerGas")
      base = Integer(node.call("eth_getBlockByNumber", "latest", false).fetch("baseFeePerGas"), 16)
      Evm::Transaction.erc20_transfer(**draft, max_priority_fee: tip, max_fee: (base * 2) + tip, gas: gas).sign!(held)
    end

    # Sends the transaction hob wrote down. A node that already has it, or
    # one that has seen it land, says so as an error; the next check reads
    # the truth from the chain either way.
    def broadcast(node, verdict)
      node.call("eth_sendRawTransaction", verdict.stake_receipt["raw"])
    rescue Evm::Error => e
      Rails.logger.info("stakes: broadcasting the burn of verdict #{verdict.id}: #{e.message}")
    end
  end
end
