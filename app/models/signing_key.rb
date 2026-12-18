# The details of an OpenPGP public key, as a repository publishes it in
# repodata/repomd.xml.key: what zypper shows when it asks you to trust the key.
# It reads the primary key and its first user ID. The expiry comes from the
# newest self-signature of that user ID, because openSUSE extends the expiry
# of its keys with new signatures. It does not verify the signatures.
# ponytail: version 4 keys only, which all checked repositories use. Add the version 6 fingerprint (SHA-256) when one appears.
class SigningKey
  class Error < StandardError; end

  attr_reader :fingerprint, :user_id, :created_at, :expires_at

  # Raises Error if armored holds no readable version 4 public key.
  def initialize(armored)
    block = armored.to_s[/^-----BEGIN PGP PUBLIC KEY BLOCK-----\r?\n(.*?)^-----END PGP PUBLIC KEY BLOCK-----/m, 1] or
      raise Error, "no public key block"
    # Armor headers, such as Version:, end with an empty line. The line that starts with = is the checksum.
    base64 = block.split(/^\r?\n/, 2).last.lines.reject { it.start_with?("=") }.join
    read(base64.unpack1("m"))
    raise Error, "no public key" unless fingerprint
  end

  def expired? = expires_at.present? && expires_at < Time.current

  private

  PUBLIC_KEY = 6
  SIGNATURE = 2
  USER_ID = 13
  # Signature types that certify a user ID.
  CERTIFICATIONS = (0x10..0x13)
  # Signature subpackets: creation time, key expiration time, issuer key ID, issuer fingerprint.
  CREATED, KEY_EXPIRES, ISSUER, ISSUER_FINGERPRINT = 2, 9, 16, 33

  # Reads the packets up to the second user ID or the first subkey.
  def read(bytes)
    io = StringIO.new(bytes)
    newest = nil
    until io.eof?
      tag, body = packet(io)
      case tag
      when PUBLIC_KEY
        break if fingerprint

        public_key(body)
      when USER_ID
        break if user_id

        @user_id = body.force_encoding(Encoding::UTF_8).scrub
      when SIGNATURE
        signature = self_signature(body) if user_id
        newest = signature if signature && (newest.nil? || signature[:created] > newest[:created])
      else
        break if user_id
      end
    end
    @expires_at = created_at + newest[:expires] if newest&.dig(:expires)&.positive?
  end

  def public_key(body)
    raise Error, "key version #{body.getbyte(0)} is not supported" unless body.getbyte(0) == 4

    @created_at = Time.at(body.byteslice(1, 4).unpack1("N")).utc
    @fingerprint = Digest::SHA1.hexdigest([ 0x99, body.bytesize ].pack("Cn") + body).upcase
  end

  # { created:, expires: seconds after the key creation, or nil } of a version 4
  # certification by the key itself, or nil for any other signature.
  def self_signature(body)
    return unless body.getbyte(0) == 4 && CERTIFICATIONS.cover?(body.getbyte(1))

    hashed_length = body.byteslice(4, 2).unpack1("n")
    hashed = subpackets(body.byteslice(6, hashed_length))
    unhashed = subpackets(body.byteslice(8 + hashed_length, body.byteslice(6 + hashed_length, 2).unpack1("n")))
    issuer = hashed[ISSUER_FINGERPRINT]&.byteslice(1..)&.unpack1("H*") || (hashed[ISSUER] || unhashed[ISSUER])&.unpack1("H*")
    return unless issuer && fingerprint.end_with?(issuer.upcase)

    { created: hashed[CREATED].to_s.unpack1("N").to_i, expires: hashed[KEY_EXPIRES]&.unpack1("N") }
  end

  # { type => data } of the subpackets of a signature.
  def subpackets(bytes)
    io = StringIO.new(bytes)
    result = {}
    until io.eof?
      data = io.read(length(io))
      result[data.getbyte(0) & 0x7F] = data.byteslice(1..)
    end
    result
  end

  # [ tag, body ] of the next packet, in the old or the new format.
  def packet(io)
    header = io.readbyte
    raise Error, "invalid packet header" unless header.anybits?(0x80)
    return [ header & 0x3F, io.read(length(io)) ] if header.anybits?(0x40)

    size = [ 1, 2, 4 ][header & 3] or raise Error, "packet of indeterminate length"
    [ (header >> 2) & 0x0F, io.read(io.read(size).unpack1({ 1 => "C", 2 => "n", 4 => "N" }[size])) ]
  end

  # A length in the new format: one, two or five bytes.
  def length(io)
    first = io.readbyte
    if first < 192 then first
    elsif first < 255 then ((first - 192) << 8) + io.readbyte + 192
    else io.read(4).unpack1("N")
    end
  end
end
