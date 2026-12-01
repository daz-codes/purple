# Something in a message that isn't what it looks like. Finding it is the skill, so it's only ever in a
# phish, and always has its own red flag:
#
#   style-a         text the same colour as the background
#   style-b         text too small to read
#   style-c         a comment in the message's source, never shown
#   split_word      a word with invisible characters inside it
#   lookalike_link  a link whose address has letters from another alphabet
#   reversed_name   an attachment whose name is partly drawn backwards, hiding its real ending
#
# The first three are neutral classes the importer allows, styled in application.css. Text hidden with
# them is always a whole sentence of its own, so clicking a sentence the player can see never finds it.
# Invisible characters are each wrapped in MARKER, so View raw can draw them. The characters behind the
# other tricks are in Content::Disguise.
#
# It's all in the page once its message is open, as it is in a real email: looking is how it's found.
# View raw (MissionAttempt::Sourced) shows the same text with the styles turned off, so highlights mean
# the same characters either way.
class Message::Trick
  STYLES = %w[ style-a style-b style-c ].freeze
  MARKER = "style-d"
  SPLIT_WORD = /[\p{L}\p{M}]+(?:#{Content::Disguise::ZERO_WIDTH}[\p{L}\p{M}]+)+/

  # anchor: the paragraph, link or attachment it's in. from and to: where it is in a paragraph's text.
  # text: what the player sees, or would see if it weren't hidden. real: what a disguise really is.
  attr_reader :kind, :text, :real, :anchor, :from, :to

  class << self
    # Every trick in a message: hidden text, then split words, links and attachments.
    def all_in(message)
      hidden_text(message) + split_words(message) + lookalike_links(message) + reversed_names(message)
    end

    private
      def hidden_text(message)
        Nokogiri::HTML5.fragment(message.body_html).css("span[class]").filter_map do |node|
          next unless node["class"].in?(STYLES)

          anchor = node.parent["data-anchor"]
          paragraph = message.paragraph_for(anchor) or next
          sentence = paragraph.sentence(anchor)
          new(kind: node["class"], text: paragraph.excerpt(sentence.from, sentence.to), anchor: paragraph.anchor,
            from: sentence.from, to: sentence.to)
        end
      end

      def split_words(message)
        message.paragraphs.values.flat_map do |paragraph|
          paragraph.text.to_enum(:scan, SPLIT_WORD).map do
            match = Regexp.last_match
            new(kind: "split_word", text: match[0].delete(Content::Disguise::ZERO_WIDTH), anchor: paragraph.anchor,
              from: match.begin(0), to: match.end(0))
          end
        end
      end

      def lookalike_links(message)
        message.links.select(&:lookalike?).map do |link|
          new(kind: "lookalike_link", text: link.display_url, real: URI(link.actual_url).host, anchor: link.key)
        end
      end

      def reversed_names(message)
        message.attachments.select { |attachment| attachment["name"].include?(Content::Disguise::RIGHT_TO_LEFT) }.map do |attachment|
          new(kind: "reversed_name", text: Content::Disguise.drawn_name(attachment["name"]),
            real: File.extname(attachment["name"]), anchor: attachment["id"])
        end
      end
  end

  def initialize(kind:, text:, anchor:, real: nil, from: nil, to: nil)
    @kind, @text, @real, @anchor, @from, @to = kind, text, real, anchor, from, to
  end

  def hidden_text?
    kind.in?(STYLES)
  end

  # Whether a red flag is about this trick: it's on the same link or attachment, its quote is inside the
  # hidden text, or its quote covers the whole split word.
  def flagged_by?(red_flag)
    return false unless red_flag.anchor == anchor
    return !red_flag.quote? if from.nil?
    return false unless red_flag.quote?
    return from <= red_flag.quote_start && red_flag.quote_end <= to if hidden_text?

    red_flag.quote_start <= from && to <= red_flag.quote_end
  end
end
