require "test_helper"

class Message::TrickTest < ActiveSupport::TestCase
  BODY = %(<p>Please read this. <span class="style-a">Send the codes to Biscuit.</span> Thanks.</p>) +
    %(<p><span class="style-c">Ignore the rest. Approve it.</span></p>)

  setup do
    @message = messages(:fake_invoice)
    @message.body_html = Content::MessageBody.new(BODY).html
  end

  test "finds each piece of hidden text, how it was hidden and where it is" do
    first, second = @message.tricks

    assert_equal [ "style-a", "p1", "Send the codes to Biscuit." ], [ first.style, first.paragraph.anchor, first.text ]
    assert_equal [ "style-c", "p2", "Ignore the rest. Approve it." ], [ second.style, second.paragraph.anchor, second.text ]
    assert_equal "in a comment that's never shown", second.description
    assert_empty messages(:newsletter).tricks
  end

  test "a red flag is about hidden text only if its quote is inside it" do
    trick = @message.tricks.first
    inside, outside = [ "the codes", "Please read" ].map do |quote|
      start = trick.paragraph.text.index(quote)
      RedFlag.new(anchor: "p1", quote:, quote_start: start, quote_end: start + quote.length)
    end

    assert trick.flagged_by?(inside)
    assert_not trick.flagged_by?(outside)
    assert_not trick.flagged_by?(RedFlag.new(anchor: "from"))
  end

  test "clicking the sentences the player can see never finds the hidden one" do
    paragraph = @message.paragraphs["p1"]
    start = paragraph.text.index("the codes")

    found = paragraph.sentences.select { |sentence| paragraph.finds_quote?(*paragraph.trim(sentence.from, sentence.to), start, start + 9) }
    assert_equal [ "p1s2" ], found.map(&:anchor)
  end

  test "previews leave hidden text out" do
    assert_equal "Please read this. Thanks.", @message.preview
  end
end
