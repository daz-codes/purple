# A host name as browsers and the internet's name system write it: any label with letters outside ASCII
# becomes "xn--" and an ASCII version (RFC 3492). It gives a lookalike address away:
#
#   Content::Punycode.new("l\u0430rkhill.example").to_s # => "xn--lrkhill-2fg.example" (the first "a" is Cyrillic)
#
# It only encodes, and expects lowercase labels: the importer only accepts those.
# test/models/content/punycode_test.rb checks it against an established library.
class Content::Punycode
  BASE, TMIN, TMAX, SKEW, DAMP, INITIAL_BIAS, INITIAL_N = 36, 1, 26, 38, 700, 72, 128
  DIGITS = [ *"a".."z", *"0".."9" ].freeze

  def initialize(host)
    @host = host
  end

  def to_s
    @host.split(".", -1).map { |label| label.ascii_only? ? label : "xn--#{encode(label)}" }.join(".")
  end

  private
    def encode(label)
      points = label.codepoints
      basic = points.select { |point| point < INITIAL_N }
      output = basic.pack("U*")
      output << "-" if basic.any?

      n, delta, bias, handled = INITIAL_N, 0, INITIAL_BIAS, basic.size
      while handled < points.size
        following = points.select { |point| point >= n }.min
        delta += (following - n) * (handled + 1)
        n = following
        points.each do |point|
          delta += 1 if point < n
          next unless point == n

          output << variable_length(delta, bias)
          bias = adapt(delta, handled + 1, first: handled == basic.size)
          delta = 0
          handled += 1
        end
        delta += 1
        n += 1
      end
      output
    end

    def variable_length(number, bias)
      digits = +""
      (BASE..).step(BASE) do |k|
        threshold = (k - bias).clamp(TMIN, TMAX)
        return digits << DIGITS[number] if number < threshold

        digits << DIGITS[threshold + (number - threshold) % (BASE - threshold)]
        number = (number - threshold) / (BASE - threshold)
      end
    end

    def adapt(delta, count, first:)
      delta = first ? delta / DAMP : delta / 2
      delta += delta / count
      k = 0
      while delta > ((BASE - TMIN) * TMAX) / 2
        delta /= BASE - TMIN
        k += BASE
      end
      k + (BASE - TMIN + 1) * delta / (delta + SKEW)
    end
end
