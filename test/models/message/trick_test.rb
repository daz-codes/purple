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

    assert_equal [ "style-a", "p1", "Send the codes to Biscuit." ], [ first.kind, first.anchor, first.text ]
    assert_equal [ "style-c", "p2", "Ignore the rest. Approve it." ], [ second.kind, second.anchor, second.text ]
    assert_empty messages(:newsletter).tricks
  end

  test "a red flag is about hidden text only if its quote is inside it" do
    trick = @message.tricks.first
    inside, outside = [ "the codes", "Please read" ].map do |quote|
      start = @message.paragraphs["p1"].text.index(quote)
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

  test "finds a split word, and only a red flag that quotes all of it is about it" do
    @message.body_html = Content::MessageBody.new("<p>Confirm your p\u200Bass\u200Bword today.</p>").html
    trick = @message.tricks.sole
    text = @message.paragraphs["p1"].text
    quoting = ->(from, to) { RedFlag.new(anchor: "p1", quote: text[from...to], quote_start: from, quote_end: to) }

    assert_equal [ "split_word", "password", "p\u200Bass\u200Bword" ], [ trick.kind, trick.text, text[trick.from...trick.to] ]
    assert trick.flagged_by?(quoting.(trick.from, trick.to))
    assert trick.flagged_by?(quoting.(0, trick.to))
    assert_not trick.flagged_by?(quoting.(trick.from, trick.to - 1))
    assert_equal "Confirm your password today.", @message.preview
  end

  test "finds a lookalike link and a name drawn backwards, each with a red flag on it" do
    @message.body_html = Content::MessageBody.new("<p>Hello.</p>").html
    @message.attachments = [ { "id" => "a1", "name" => "invoice\u202Efdp.exe" }, { "id" => "a2", "name" => "notes.pdf" } ]
    @message.links.first.update!(actual_url: "https://xn--lrkhill-2fg.example/x", display_url: "l\u0430rkhill.example")
    link, name = @message.tricks

    assert_equal [ "lookalike_link", "l1", "xn--lrkhill-2fg.example" ], [ link.kind, link.anchor, link.real ]
    assert_equal [ "reversed_name", "a1", "invoiceexe.pdf", ".exe" ], [ name.kind, name.anchor, name.text, name.real ]
    assert link.flagged_by?(RedFlag.new(anchor: "l1"))
    assert_not link.flagged_by?(RedFlag.new(anchor: "a1"))
    assert name.flagged_by?(RedFlag.new(anchor: "a1"))
  end

  test "previews don't run paragraphs together" do
    @message.body_html = Content::MessageBody.new("<p>One.</p><ul><li>Two</li><li>Three</li></ul><p>Four<br>Five</p>").html

    assert_equal "One. Two Three Four Five", @message.preview
  end

  test "previews leave hidden text out" do
    assert_equal "Please read this. Thanks.", @message.preview
  end
end
