require "test_helper"

class Content::DisguiseTest < ActiveSupport::TestCase
  test "finds invisible, unusual and non-Latin characters" do
    %w[ 200B 200C 200D 2060 FEFF 00AD 202A 202E 2066 2069 061C 180E E0041 E0001 FE00 E0100 180B 034F 115F 3164 FFA0
        2800 FE0F 0251 0131 028F 00A0 2003 202F 3000 2028 2029 0000 0007 007F 0085 0430 03BF 0531 13A0 1D44E E000 ].each do |code|
      assert_equal [ format("U+%04X", code.hex) ], Content::Disguise.unexpected_in("a#{[ code.hex ].pack("U")}b"), code
    end
  end

  test "leaves ordinary writing alone: accents, punctuation, symbols and emoji, joined ones too" do
    text = "Caf\u00E9, na\u00EFve: \u201Cyes\u201D \u2026 \u00A3860.40 \u2192 5 \u00D7 3 \u2013 ok\r\n\t" \
      "\u{1F512} \u2615 \u26A0\uFE0F \u{1F44B}\u{1F3FD} \u{1F469}\u200D\u{1F4BB} \u{1F469}\u{1F3FD}\u200D\u{1F4BB} " \
      "\u2764\uFE0F\u200D\u{1F525} 1\uFE0F\u20E3 \u0141\u00F3d\u017A S\u00F8ren \u00C6gir stra\u00DFe"

    assert_empty Content::Disguise.unexpected_in(text)
    assert_equal [ "U+200D" ], Content::Disguise.unexpected_in("\u{1F469}\u200Dword")
    assert_equal [ "U+200D" ], Content::Disguise.unexpected_in("12\u200D34")
    assert_equal [ "U+FE0F" ], Content::Disguise.unexpected_in("1\uFE0F2")
    assert_equal [ "U+FE0F" ], Content::Disguise.unexpected_in("\u2764\uFE0F\uFE0F")
  end

  test "only allows what it's asked to" do
    text = "pass\u200Bword\u202E"

    assert_equal [ "U+202E" ], Content::Disguise.unexpected_in(text, allow: [ Content::Disguise::ZERO_WIDTH ])
  end

  test "names can't hide behind a disguise" do
    [ "Pay\u200BPal", "P\u0430yPal", "Pay\uFE00Pal", "Pa\u0301yPal", "\uFF30\uFF41\uFF59\uFF30\uFF41\uFF4C" ].each do |name|
      assert_equal [ "paypal" ], Content::ReservedNames.unreserved_names_in("Pay with #{name} now").map(&:downcase).uniq, name.dump
    end
    [ "real\u200Bbank.com", "re\u0430lbank.com", "realbank.c\u043Em" ].each do |name|
      assert_includes Content::ReservedNames.unreserved_names_in("Go to #{name} now"), "realbank.com", name.dump
    end
    assert_includes Content::ReservedNames.unreserved_names_in("Go to www.\u0142loyds.com now"), "www.lloyds.com"
    assert_includes Content::ReservedNames.unreserved_names_in("Pay\u2800Pal"), "PayPal"
    assert_empty Content::ReservedNames.unreserved_names_in("Go to l\u0430rkhill.example now")
  end

  test "draws a name as it's shown" do
    assert_equal "invoiceexe.pdf", Content::Disguise.drawn_name("invoice\u202Efdp.exe")
    assert_equal "invoice.pdf", Content::Disguise.drawn_name("invoice.pdf")
  end

  # What a reviewer reads must be what runs, so these are always written as escapes.
  test "no source file contains an invisible, bidirectional or lookalike character" do
    files = Rails.root.glob("{app,config,db,lib,script,test}/**/*.{rb,erb,js,css,yml}").reject { |file| file.to_s.include?("/builds/") }

    assert_operator files.size, :>, 300
    files.each do |file|
      found = Content::Disguise.unexpected_in(file.read(encoding: "UTF-8"))
      assert_empty found, "#{file.relative_path_from(Rails.root)} contains #{found.join(", ")}"
    end
  end
end
