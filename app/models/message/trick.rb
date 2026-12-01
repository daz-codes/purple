# Text hidden in a message's body: it's there, but the player can't see it. Finding it is the skill, so
# it's only ever in a phish, and always has a red flag.
#
# Each way of hiding text is a neutral class the importer allows, styled in application.css:
#
#   style-a  the same colour as the background
#   style-b  too small to read
#   style-c  a comment in the message's source, never shown
#
# Hidden text is always a whole sentence of its own, so clicking a sentence the player can see never
# finds it. It's ordinary text in the page, as it is in a real email: looking is how it's found. View raw
# (MissionAttempt::Sourced) shows the same text with the styles turned off, so highlights mean the same
# characters either way.
class Message::Trick
  STYLES = %w[ style-a style-b style-c ].freeze
  DESCRIPTIONS = {
    "style-a" => "in the same colour as the background",
    "style-b" => "in text too small to read",
    "style-c" => "in a comment that's never shown"
  }.freeze

  attr_reader :style, :paragraph, :sentence

  # Every piece of hidden text in a message, in order.
  def self.all_in(message)
    Nokogiri::HTML5.fragment(message.body_html).css("span[class]").filter_map do |node|
      next unless node["class"].in?(STYLES)

      anchor = node.parent["data-anchor"]
      paragraph = message.paragraph_for(anchor) or next
      new(style: node["class"], paragraph:, sentence: paragraph.sentence(anchor))
    end
  end

  def initialize(style:, paragraph:, sentence:)
    @style, @paragraph, @sentence = style, paragraph, sentence
  end

  def text
    paragraph.excerpt(sentence.from, sentence.to)
  end

  # How it was hidden, for the debrief: "in text too small to read".
  def description
    DESCRIPTIONS.fetch(style)
  end

  # Whether a red flag is about this hidden text: its quote is inside it.
  def flagged_by?(red_flag)
    red_flag.quote? && red_flag.anchor == paragraph.anchor &&
      sentence.from <= red_flag.quote_start && red_flag.quote_end <= sentence.to
  end
end
