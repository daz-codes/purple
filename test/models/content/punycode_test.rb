require "test_helper"
require "addressable/idna"

class Content::PunycodeTest < ActiveSupport::TestCase
  test "gives a lookalike address away, and leaves an ordinary one alone" do
    assert_equal "xn--lrkhill-2fg.example", Content::Punycode.new("l\u0430rkhill.example").to_s
    assert_equal "itportal.larkhill.example", Content::Punycode.new("itportal.larkhill.example").to_s
  end

  test "agrees with an established library, for every lookalike in every place, and for other alphabets" do
    letters = Content::Disguise::LOOKALIKES.keys
    labels = letters.flat_map { |letter| [ "#{letter}b", "b#{letter}", "bank#{letter}ing", "a-#{letter}#{letter}-z1" ] } +
      letters.combination(3).map { |three| "x#{three.join("k")}" } + [ letters.join, "#{letters.reverse.join}abc" ] +
      [ "b\u00FCcher", "m\u00FCnchen-ost", "\u4F8B\u3048", "\u05D0\u05D1c" ]

    labels.each do |label|
      assert_equal Addressable::IDNA.to_ascii("#{label}.example"), Content::Punycode.new("#{label}.example").to_s, label
    end
  end
end
