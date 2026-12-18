require "strscan"

# Compares RPM versions in the order that rpm and zypper use (rpmvercmp).
# A version splits into segments of digits or letters. Digits compare as
# numbers and win against letters. A longer version wins, so 16.0+leap is
# newer than 16.0. A segment after ~ makes it older, one after ^ newer.
module RpmVersion
  module_function

  # Compares two [epoch, version, release] arrays. Returns -1, 0 or 1.
  def compare_evr(a, b)
    (a[0].to_i <=> b[0].to_i).nonzero? || compare(a[1], b[1]).nonzero? || compare(a[2], b[2])
  end

  # Compares two version or release strings. Returns -1, 0 or 1.
  def compare(a, b)
    a = StringScanner.new(a.to_s)
    b = StringScanner.new(b.to_s)
    loop do
      a.skip(/[^[:alnum:]~^]+/)
      b.skip(/[^[:alnum:]~^]+/)

      if a.peek(1) == "~" || b.peek(1) == "~"
        return a.peek(1) == "~" ? -1 : 1 unless a.peek(1) == b.peek(1)

        a.getch
        b.getch
        next
      end

      if a.peek(1) == "^" || b.peek(1) == "^"
        return -1 if a.eos?
        return 1 if b.eos?
        return 1 unless a.peek(1) == "^"
        return -1 unless b.peek(1) == "^"

        a.getch
        b.getch
        next
      end

      break if a.eos? || b.eos?

      numeric = a.match?(/\d/)
      pattern = numeric ? /\d+/ : /[[:alpha:]]+/
      one = a.scan(pattern)
      two = b.scan(pattern)
      return numeric ? 1 : -1 unless two

      result = numeric ? number_key(one) <=> number_key(two) : one <=> two
      return result unless result.zero?
    end
    return 0 if a.eos? && b.eos?

    a.eos? ? -1 : 1
  end

  # Without leading zeros, a longer number is larger.
  def number_key(digits)
    digits = digits.sub(/\A0+/, "")
    [ digits.size, digits ]
  end
end
