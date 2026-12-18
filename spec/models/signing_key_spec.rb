require "rails_helper"

RSpec.describe SigningKey do
  # gpg --show-keys gives the same values for these keys.
  it "reads the fingerprint, user ID, creation and expiry of a key" do
    key = described_class.new(file_fixture("keys/opensuse.asc").read)

    expect(key).to have_attributes(fingerprint: "AD485664E901B867051AB15F35A2F86E29B700A4",
      user_id: "openSUSE Project Signing Key <opensuse@opensuse.org>",
      created_at: Time.at(1_655_733_794).utc, expires_at: Time.at(1_906_100_280).utc)
    expect(key).not_to be_expired
  end

  it "reads a key that does not expire" do
    key = described_class.new(file_fixture("keys/microsoft.asc").read)

    expect(key).to have_attributes(fingerprint: "BC528686B50D79E339D3721CEB3E94ADBE1229CF", expires_at: nil)
    expect(key).not_to be_expired
  end

  describe "with packets in the new format" do
    def length(n) = n < 192 ? [ n ].pack("C") : [ ((n - 192) >> 8) + 192, (n - 192) & 0xFF ].pack("CC")
    def packet(tag, body) = [ 0xC0 | tag ].pack("C") + length(body.bytesize) + body
    def armor(bytes) = "-----BEGIN PGP PUBLIC KEY BLOCK-----\nVersion: test\n\n#{[ bytes ].pack("m")}=abcd\n-----END PGP PUBLIC KEY BLOCK-----\n"
    # A subpacket with a five-byte length.
    def subpacket(type, data) = [ 255, data.bytesize + 1, type ].pack("CNC") + data

    # A version 4 certification, with the issuer key ID in the unhashed subpackets.
    def certification(issuer, created, expires)
      hashed = subpacket(2, [ created ].pack("N")) + subpacket(9, [ expires ].pack("N"))
      unhashed = subpacket(16, [ issuer ].pack("H*"))
      packet(2, [ 4, 0x13, 1, 8, hashed.bytesize ].pack("C4n") + hashed + [ unhashed.bytesize ].pack("n") + unhashed + "\x00\x00")
    end

    let(:body) { [ 4, 1_000_000 ].pack("CN") + ("x" * 300) }
    let(:fingerprint) { Digest::SHA1.hexdigest([ 0x99, body.bytesize ].pack("Cn") + body).upcase }

    it "takes the expiry of the newest self-signature and stops at the first subkey" do
      bytes = packet(6, body) + packet(13, "Test <test@example.org>") +
        certification(fingerprint[-16..], 2_000_000, 100) + certification(fingerprint[-16..], 3_000_000, 500) +
        certification("0123456789ABCDEF", 4_000_000, 900) + packet(14, body) + certification(fingerprint[-16..], 5_000_000, 999)

      key = described_class.new(armor(bytes))

      expect(key).to have_attributes(fingerprint:, user_id: "Test <test@example.org>", expires_at: Time.at(1_000_500).utc)
      expect(key).to be_expired
    end

    it "raises on a key that it cannot read" do
      expect { described_class.new("garbage") }.to raise_error(SigningKey::Error, "no public key block")
      expect { described_class.new(armor(packet(13, "only a user ID"))) }.to raise_error(SigningKey::Error, "no public key")
      expect { described_class.new(armor(packet(6, [ 3 ].pack("C") + body))) }.to raise_error(SigningKey::Error, "key version 3 is not supported")
      expect { described_class.new(armor("\x01")) }.to raise_error(SigningKey::Error, "invalid packet header")
      expect { described_class.new(armor("\x9B")) }.to raise_error(SigningKey::Error, "packet of indeterminate length")
    end
  end
end
