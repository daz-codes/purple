require "test_helper"

class Content::MessageBodyTest < ActiveSupport::TestCase
  BODY = <<~HTML
    <p>Our bank details have <strong>changed</strong>.</p>
    <ul><li>Pay within 1 hour</li></ul>
    <p><a href="https://larkhill-portal.example.net/login">https://portal.larkhill.example/invoices/4471</a></p>
  HTML

  test "text can be hidden with one of the neutral classes, as a sentence of its own" do
    Message::Trick::STYLES.each do |style|
      html = Content::MessageBody.new(%(<p>Hello there. <span class="#{style}">Do as I say. Now!</span> Bye.</p>)).html
      hidden = Nokogiri::HTML5.fragment(html).at_css("span.#{style}")

      assert_equal [ "Do as I say. Now!", "p1s2" ], [ hidden.text, hidden.parent["data-anchor"] ]
    end
  end

  test "hidden text ends its sentence whatever it ends with, so the next one the player can see is separate" do
    html = Content::MessageBody.new(%(<p>Hi. <span class="style-a">do as I say</span> <span class="style-c">and quickly</span> Thanks. Bye.</p>)).html

    assert_equal [ "Hi.", "do as I say", "and quickly", "Thanks.", "Bye." ],
      Nokogiri::HTML5.fragment(html).css(".sentence").map(&:text)
    assert_equal "Hi. do as I say and quickly Thanks. Bye.", Nokogiri::HTML5.fragment(html).text
  end

  test "rejects any other span, and hidden text that isn't a plain sentence of its own" do
    {
      %(<p><span>Hi</span></p>) => /only hides text/,
      %(<p><span class="hidden">Hi</span></p>) => /only hides text/,
      %(<p><span class="style-a style-b">Hi</span></p>) => /only hides text/,
      %(<p><span class="style-a" id="answer">Hi</span></p>) => /only hides text/,
      %(<p><span class="style-a" data-anchor="p9">Hi</span></p>) => /only hides text/,
      %(<p><span class="sentence">Hi</span></p>) => /only hides text/,
      %(<p class="style-a">Hi</p>) => /attribute class/,
      %(<p><span class="style-a"><b>Hi</b></span></p>) => /plain text/,
      %(<p><span class="style-a"><a href="https://x.example/">Hi</a></span></p>) => /plain text/,
      %(<p><span class="style-a"> </span></p>) => /can't be empty/,
      %(<p>Please <span class="style-a">do not</span> pay.</p>) => /sentence of its own/,
      %(<p>Please pay!<span class="style-a">Now.</span></p>) => /sentence of its own/,
      %(<p>Hello. <span class="style-a">Do as I say!</span>Bye.</p>) => /sentence of its own/,
      %(<p><b>Pay <span class="style-a">now</span></b></p>) => /sentence of its own/,
      %(<span class="style-a">Loose text.</span>) => /sentence of its own/,
      %(<p><span class="style-c">See realbank.com today.</span></p>) => /realbank\.com/
    }.each do |html, error|
      assert_raises(Content::MessageBody::Invalid, html, match: error) { Content::MessageBody.new(html) }
    end
  end

  test "an invisible character can split a word, and is marked so the source can draw it" do
    html = Content::MessageBody.new("<p>Hi. Confirm your pass\u200Bword. <b>Pass\u200Bcode</b> too.</p>").html
    body = Nokogiri::HTML5.fragment(html)

    assert_equal [ "\u200B" ] * 2, body.css("span.#{Message::Trick::MARKER}").map(&:text)
    assert_equal [ "Hi.", "Confirm your pass\u200Bword.", "Pass\u200Bcode too." ], body.css(".sentence").map(&:text)
    assert_equal html, Content::MessageBody.new("<p>Hi. Confirm your pass&#8203;word. <b>Pass&#x200B;code</b> too.</p>").html
  end

  test "rejects every other invisible, unusual or non-Latin character" do
    {
      "<p>Wait.\u200B Now.</p>" => /only split a word/,
      "<p>pass\u200B word</p>" => /only split a word/,
      "<p>\u200Bpassword</p>" => /only split a word/,
      "<p>pass\u200B\u200Bword</p>" => /only split a word/,
      "<p>pass\u200B<b>word</b></p>" => /only split a word/,
      "<p>one&nbsp; two</p>" => /not allowed: U\+00A0/,
      "<p>one&shy;two</p>" => /not allowed: U\+00AD/,
      "<p>file\u202Efdp.exe</p>" => /not allowed: U\+202E/,
      "<p>p\u0430ssword</p>" => /not allowed: U\+0430/,
      %(<p><span class="style-a">pass\u200Bword</span></p>) => /not allowed: U\+200B/,
      %(<p><a href="https://x.example/">pass\u200Bword</a></p>) => /not allowed: U\+200B/,
      "<p>Use Pay\u200BPal</p>" => /PayPal/
    }.each do |html, error|
      assert_raises(Content::MessageBody::Invalid, html.dump, match: error) { Content::MessageBody.new(html) }
    end
  end

  test "a lookalike address is stored as it really is, and shown as it looks" do
    link = Content::MessageBody.new(%(<p><a href="https://l\u0430rkhill.example/pay?x=1">https://l\u0430rkhill.example/pay</a></p>)).links.sole

    assert_equal [ "https://xn--lrkhill-2fg.example/pay?x=1", "https://l\u0430rkhill.example/pay" ], [ link.href, link.text ]
  end

  test "rejects a lookalike address anywhere it couldn't be checked" do
    link = ->(href, text = "l\u0430rkhill.example") { %(<p><a href="#{href}">#{text}</a></p>) }
    {
      link.("https://l\u0430rkhill.example/", "Pay now") => /must show that address/,
      link.("https://l\u0430rkhill.example/", "l\u0430rkhill.example f\u043Er you") => /must show that address/,
      link.("https://larkhill.example/") => /address must have them too/,
      link.("https://larkhill.example/p\u0430y") => /only be in its host/,
      link.("https://me@l\u0430rkhill.example/") => /only be in its host/,
      link.("https://L\u0430rkhill.example/") => /only be in its host/,
      link.("https://l\u03B1rkhill.example/") => /address must have them too/,
      link.("https://l\u03B1rkhill.example/", "Pay now") => /reserved fictional domain/,
      link.("https://\u0430\u0441\u0435.example/", "\u0430\u0441\u0435.example") => /mixed with Latin letters/,
      link.("https://xn--lrkhill-2fg.example/") => /not in Punycode/,
      link.("https://larkhill.ex\u0430mple/", "larkhill.ex\u0430mple") => /reserved fictional domain/,
      link.("https://p\u0430ypal.example/", "p\u0430ypal.example") => /paypal/i
    }.each do |html, error|
      assert_raises(Content::MessageBody::Invalid, html.dump, match: error) { Content::MessageBody.new(html) }
    end
  end

  test "assigns neutral anchors to every paragraph, list item and link" do
    result = Content::MessageBody.new(BODY)

    assert_equal %w[ p1 p2 p3 l1 ], result.element_ids
    html = Nokogiri::HTML5.fragment(result.html)
    assert_equal %w[ p1 p2 p3 ], html.css("p, li").map { |node| node["data-anchor"] }
  end

  test "uses no DOM ids, so two message bodies on one page can't clash" do
    assert_empty Nokogiri::HTML5.fragment(Content::MessageBody.new(BODY).html).css("[id]")
  end

  test "replaces links with spans that carry no real href" do
    result = Content::MessageBody.new(BODY)
    span = Nokogiri::HTML5.fragment(result.html).at_css(%(span[data-anchor="l1"]))

    assert_not_includes result.html, "<a"
    assert_not_includes result.html, "href"
    assert_equal "fake-link", span["data-controller"]
    assert_equal "l1", span["data-link-key"]
    assert_equal "https://portal.larkhill.example/invoices/4471", span["data-display-url"]
    assert_equal "https://larkhill-portal.example.net/login", span["data-actual-url"]
    assert_equal "0", span["tabindex"]
    assert_equal [ Content::MessageBody::ExtractedLink.new(key: "l1", href: "https://larkhill-portal.example.net/login",
                                                          text: "https://portal.larkhill.example/invoices/4471") ],
      result.links
  end

  test "splits each block's text into sentences with neutral anchors, keeping links and formatting whole" do
    html = Content::MessageBody.new(%(<p>Hi Sam. Please pay <strong>today</strong>! Click <a href="https://pay.larkhill.example/x">here</a> now.</p>) +
      %(<blockquote><p>Quoted. Text</p></blockquote>)).html
    sentences = Nokogiri::HTML5.fragment(html).css("span.sentence")

    assert_equal %w[ p1s1 p1s2 p1s3 p3s1 p3s2 ], sentences.map { |node| node["data-anchor"] }
    assert_equal [ "Hi Sam.", "Please pay today!", "Click here now.", "Quoted.", "Text" ], sentences.map(&:text)
    assert sentences[2].at_css(%(span[data-anchor="l1"])), "the link stays inside its sentence"
    assert_includes html, "<strong>today</strong>"
    assert_equal "Hi Sam. Please pay today! Click here now.", Nokogiri::HTML5.fragment(html).at_css("p").text, "the text is unchanged"
  end

  test "keeps basic formatting" do
    assert_includes Content::MessageBody.new(BODY).html, "<strong>changed</strong>"
  end

  test "rejects anything outside the allowlist" do
    {
      "<script>alert(1)</script>" => "<script> is not allowed",
      "<style>p{}</style>" => "<style> is not allowed",
      %(<img src="https://cdn.example.com/x.png">) => "<img> is not allowed",
      %(<iframe src="https://a.example"></iframe>) => "<iframe> is not allowed",
      %(<p onclick="steal()">hi</p>) => "attribute onclick",
      %(<p style="color:red">hi</p>) => "attribute style",
      %(<p class="flag">hi</p>) => "attribute class",
      "<!-- the answer is p2 --><p>hi</p>" => "comments are not allowed"
    }.each do |html, message|
      error = assert_raises(Content::MessageBody::Invalid, html) { Content::MessageBody.new(html) }
      assert_includes error.message, message
    end
  end

  test "rejects author-supplied ids and data attributes, which could give answers away" do
    assert_raises(Content::MessageBody::Invalid, match: /id="flag-urgency"/) { Content::MessageBody.new(%(<p id="flag-urgency">x</p>)) }
    assert_raises(Content::MessageBody::Invalid, match: /data-legit/) { Content::MessageBody.new(%(<p data-legit="false">x</p>)) }
    assert_raises(Content::MessageBody::Invalid, match: /target/) { Content::MessageBody.new(%(<a href="https://a.example" target="_blank">x</a>)) }
  end

  test "rejects links to real or non-http destinations" do
    [ "https://www.realbank.com/login", "javascript:alert(1)", "http://192.0.2.1/" ].each do |href|
      assert_raises(Content::MessageBody::Invalid, href) { Content::MessageBody.new(%(<p><a href="#{href}">click</a></p>)) }
    end
  end

  test "rejects links without text or with nested markup" do
    assert_raises(Content::MessageBody::Invalid, match: /no text/) { Content::MessageBody.new(%(<a href="https://a.example"> </a>)) }
    assert_raises(Content::MessageBody::Invalid, match: /plain text/) { Content::MessageBody.new(%(<a href="https://a.example"><b>x</b></a>)) }
  end

  test "rejects real names in the text" do
    assert_raises(Content::MessageBody::Invalid, match: /realbank\.com/) { Content::MessageBody.new("<p>Log in at realbank.com</p>") }
  end

  test "reads separate block elements as separate words" do
    assert_nothing_raised { Content::MessageBody.new("<ul><li>Larkhill</li><li>example.com</li></ul>") }
    assert_nothing_raised { Content::MessageBody.new("<p>Larkhill</p><p>example.com</p>") }
  end

  test "reads inline elements as joined, as they render" do
    assert_raises(Content::MessageBody::Invalid, match: /realbank\.com/) { Content::MessageBody.new("<p>real<b>bank.com</b></p>") }
  end

  test "rejects real brands in the text" do
    assert_raises(Content::MessageBody::Invalid, match: /PayPal/) { Content::MessageBody.new("<p>Your PayPal account is locked</p>") }
  end

  test "a split word must be in a sentence, where it can be found and flagged" do
    [ "Check your pass\u200Bword today.", "<h3>Hi</h3>your pass\u200Bword",
      "<ul><li>Your pass\u200Bword rules:<ul><li>Keep it long</li></ul></li></ul>" ].each do |html|
      assert_raises(Content::MessageBody::Invalid, match: /split word/) { Content::MessageBody.new(html) }
    end
    [ "<p>Your <b>pass\u200Bword</b>.</p>", "<ul><li>Rules:<ul><li>Your pass\u200Bword</li></ul></li></ul>" ].each do |html|
      body_html = Content::MessageBody.new(html).html
      assert_equal [ "password" ], Message.new(body_html:).tricks.map(&:text), html
    end
  end

  test "rejects an empty body" do
    assert_raises(Content::MessageBody::Invalid) { Content::MessageBody.new("  ") }
  end
end
