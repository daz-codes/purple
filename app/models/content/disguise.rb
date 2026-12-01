module Content
  # Characters that make text look like something it isn't. Authored text can't use any of them, so
  # nothing can slip past the fiction rules and the browser and the server always count the same
  # characters. The exceptions are the tricks below, each only where the importer allows it:
  #
  # - ZERO_WIDTH splits a word with a character that isn't drawn. (MessageBody)
  # - LOOKALIKES are letters from another alphabet that look like Latin ones, in a link's address.
  #   (MessageBody)
  # - RIGHT_TO_LEFT draws the rest of a file's name backwards, so its real ending looks like part of its
  #   name. (MissionImport)
  #
  # Like ReservedNames, it works on what's allowed, not on a list of what isn't. New tricks are added here,
  # where they're reviewed.
  module Disguise
    ZERO_WIDTH = "\u200B"
    RIGHT_TO_LEFT = "\u202E"
    LOOKALIKES = {
      "\u0430" => "a", "\u0435" => "e", "\u043E" => "o", "\u0440" => "p",
      "\u0441" => "c", "\u0445" => "x", "\u0443" => "y", "\u0456" => "i"
    }.freeze
    LOOKALIKE_PATTERN = Regexp.union(LOOKALIKES.keys)

    # Latin letters that Unicode doesn't break down into plain ones, and how they're read. Any other
    # (such as a script "a" or a dotless "i") could pass for a plain letter without being read as one.
    LATIN_LETTERS = {
      "\u00E6" => "ae", "\u00C6" => "AE", "\u0153" => "oe", "\u0152" => "OE", "\u00F8" => "o", "\u00D8" => "O",
      "\u0142" => "l", "\u0141" => "L", "\u0111" => "d", "\u0110" => "D", "\u00F0" => "d", "\u00D0" => "D",
      "\u00FE" => "th", "\u00DE" => "Th", "\u00DF" => "ss", "\u1E9E" => "SS"
    }.freeze
    LATIN_PATTERN = Regexp.union(LATIN_LETTERS.keys)

    # Invisible and unassigned characters, control characters other than tab and new line, spaces and
    # line breaks other than the ordinary ones, characters that only look blank, and letters that aren't
    # Latin.
    UNEXPECTED = /[\p{Cf}\p{Cn}\p{Co}\u034F\u115F\u1160\u17B4\u17B5\u3164\uFFA0\u180B-\u180D\u180F\u2800\uFE00-\uFE0F\u{E0100}-\u{E01EF}]|[\p{Cc}&&[^\t\n\r]]|[\p{Z}&&[^ ]]|[\p{L}&&[^\p{Latin}]]/
    # Joins emoji into one, such as a person and a laptop. It's only expected between two of them.
    EMOJI_JOINER = /(?<=[\p{Emoji_Presentation}\p{Extended_Pictographic}\uFE0F\u{1F3FB}-\u{1F3FF}])\u200D(?=\p{Extended_Pictographic})/
    # Makes the symbol before it an emoji, or a digit a keycap. It's only expected after one.
    EMOJI_STYLE = /(?<=\p{Extended_Pictographic})\uFE0F|(?<=[0-9#*])\uFE0F(?=\u20E3)/

    module_function

    # Every character that shouldn't be in the text, as code points ("U+200B"), except those allowed.
    def unexpected_in(text, allow: [])
      text = text.to_s.gsub(EMOJI_JOINER, "").gsub(EMOJI_STYLE, "")
      (text.scan(UNEXPECTED) + unreadable_letters_in(text)).uniq.reject { |character| character.in?(allow) }
        .map { |character| format("U+%04X", character.ord) }
    end

    # The text with its disguise off: invisible characters gone, and other ways of writing a letter
    # (lookalikes, full-width letters, accents, letters such as a crossed "l") as the plain letter.
    def undisguised(text)
      text.to_s.gsub(/[\p{Cf}\u2800]/, "").gsub(LOOKALIKE_PATTERN, LOOKALIKES).unicode_normalize(:nfkd).gsub(/\p{Mn}/, "")
        .gsub(LATIN_PATTERN, LATIN_LETTERS)
    end

    # Latin letters that undisguised can't turn into plain ones.
    def unreadable_letters_in(text)
      text.scan(/[\p{Latin}&&[^\p{ASCII}]]/).uniq.reject { |letter| undisguised(letter).ascii_only? }
    end

    def lookalikes?(text)
      text.to_s.match?(LOOKALIKE_PATTERN)
    end

    # How a file's name is drawn: everything after RIGHT_TO_LEFT is backwards.
    def drawn_name(name)
      start, reversed = name.split(RIGHT_TO_LEFT, 2)
      "#{start}#{reversed&.reverse}"
    end
  end
end
