module Evm
  # A secp256k1 private key: its address, and signatures Ethereum can
  # recover the address from. OpenSSL does the curve arithmetic; what it
  # does not give (the recovery id) is found by recovering the public key
  # from the signature both ways and keeping the one that is ours.
  class Key
    GROUP = OpenSSL::PKey::EC::Group.new("secp256k1")
    ORDER = GROUP.order
    HALF_ORDER = OpenSSL::BN.new((ORDER.to_i / 2).to_s)

    attr_reader :address

    def self.generate
      new(OpenSSL::PKey::EC.generate("secp256k1").private_key.to_s(16).rjust(64, "0"))
    end

    # `hex`: 32 bytes as 64 hex digits, with or without 0x.
    def initialize(hex)
      digits = hex.to_s.strip.delete_prefix("0x")
      raise ArgumentError, "a private key is 64 hex digits" unless digits.match?(/\A\h{64}\z/)

      @secret = OpenSSL::BN.new(digits, 16)
      raise ArgumentError, "that private key is outside the curve's range" unless @secret > 0 && @secret < ORDER

      @public = GROUP.generator.mul(@secret)
      @pkey = build_pkey
      @address = Evm.checksum("0x#{Keccak.digest(@public.to_octet_string(:uncompressed)[1..]).byteslice(12, 20).unpack1('H*')}")
    end

    def private_hex
      @secret.to_s(16).rjust(64, "0").downcase
    end

    # Signs a 32-byte digest. -> [recovery id (0 or 1), r, s] with s in the
    # lower half of the order, as Ethereum requires.
    def sign(digest)
      raise ArgumentError, "sign a 32-byte digest" unless digest.bytesize == 32

      r, s = OpenSSL::ASN1.decode(@pkey.sign_raw(nil, digest)).value.map { |n| n.value }
      s = ORDER - s if s > HALF_ORDER
      id = [ 0, 1 ].find { |candidate| Key.recover(digest, candidate, r, s) == @public }
      raise Evm::Error, "could not find the recovery id for a signature" if id.nil?

      [ id, r.to_i, s.to_i ]
    end

    # The public point that signed `digest`, or nil.
    def self.recover(digest, id, r, s)
      r = OpenSSL::BN.new(r.to_s)
      s = OpenSSL::BN.new(s.to_s)
      point = OpenSSL::PKey::EC::Point.new(GROUP, OpenSSL::BN.new("#{id.zero? ? '02' : '03'}#{r.to_s(16).rjust(64, '0')}", 16))
      e = OpenSSL::BN.new(digest.unpack1("H*"), 16)
      r_inverse = r.mod_inverse(ORDER)
      # Q = r^-1 (sR - eG) = (-e r^-1) G + (s r^-1) R
      # Point#mul(a, b) is a * point + b * G.
      point.mul(s * r_inverse % ORDER, (ORDER - e % ORDER) * r_inverse % ORDER)
    rescue OpenSSL::PKey::EC::Point::Error
      nil
    end

    private

    # An EC key OpenSSL will sign with, from the bare scalar (RFC 5915).
    def build_pkey
      der = OpenSSL::ASN1::Sequence([
        OpenSSL::ASN1::Integer(1),
        OpenSSL::ASN1::OctetString([ private_hex ].pack("H*")),
        OpenSSL::ASN1::ObjectId("secp256k1", 0, :EXPLICIT),
        OpenSSL::ASN1::BitString(@public.to_octet_string(:uncompressed), 1, :EXPLICIT)
      ]).to_der
      OpenSSL::PKey::EC.new(der)
    end
  end
end
