require "application_system_test_case"

# Flag mode and hints on the fixture month-end mission. The fake invoice's red flags: its sender, and
# the words "Please pay today" in "Please pay today. Our bank details have changed."
class MissionFlagsAndHintsTest < ApplicationSystemTestCase
  test "notes and highlights use character offsets after emoji" do
    messages(:newsletter).update!(body_html: Content::MessageBody.new("<p>🔒 BLUEBELL is the code.</p>").html)
    sign_in users(:one)
    visit mission_path(missions(:month_end))
    click_on "Start mission"
    within("#mission_inbox") { click_on "This week at Larkhill" }

    within("#mission_reader") do
      click_on "📝 Save to notes"
      highlight "p1", "BLUEBELL"
      assert_selector "[data-testid=your-notes]", text: "BLUEBELL"
      assert_equal "BLUEBELL", evaluate_script("Array.from(CSS.highlights.get('noted'))[0].toString()")
      click_on "🚩 Flag red flags"
      highlight "p1", "BLUEBELL"
      assert_selector "[data-testid=your-flags]", text: "BLUEBELL"
      assert_equal "BLUEBELL", evaluate_script("Array.from(CSS.highlights.get('flagged'))[0].toString()")
    end

    attempt = users(:one).mission_attempts.open.sole
    assert_equal "BLUEBELL", attempt.notes.sole.text
    assert_equal 2, attempt.flags_on(messages(:newsletter)).sole.from
    accept_confirm { click_on "Stand down" }
    assert_selector "[data-testid=debrief-marked-text] mark", text: "BLUEBELL"
  end

  test "flag a part, highlight words and a sentence, take a hint, and see it all in the debrief" do
    sign_in users(:one)
    visit mission_path(missions(:month_end))
    click_on "Start mission"
    within("#mission_inbox") { click_on "This week at Larkhill" }
    within("#mission_reader") do
      assert_selector "h2", text: "This week at Larkhill"
      click_on "Archive"
    end
    within("#mission_inbox") { click_on "URGENT invoice" }

    within("#mission_reader") do
      assert_selector "h2", text: "URGENT invoice"
      click_on "🚩 Flag red flags"
      assert_text "Flag mode."

      find("[data-anchor=from]").click
      assert_selector "[data-testid=your-flags]", text: "the sender"
      assert_selector "[data-anchor=from].flagged"

      # Drag over just the words "Please pay today".
      highlight "p1", "Please pay today"
      assert_selector "[data-testid=your-flags]", text: "the sender and “Please pay today”"

      # Click a sentence to flag the whole of it, and click it again to take it off.
      find("[data-anchor=p1s2]").click
      assert_selector "[data-testid=your-flags]", text: "“Our bank details have changed.”"
      find("[data-anchor=p1s2]").click
      assert_no_text "“Our bank details have changed.”"

      # In flag mode a link is flagged, not visited.
      find(".fake-link", text: "Pay now").click
      assert_selector "[data-testid=your-flags]", text: "the link “Pay now”"
    end
    assert_no_selector "dialog[open]"
    assert_no_answers

    within("#mission_hints") do
      accept_confirm { click_on "Take a hint" }
      assert_selector "[data-testid=hints]", text: "Compare the sender domains."
    end

    within("#mission_reader") { click_on "Report phishing" }
    accept_confirm { click_on "Stand down" }

    assert_selector "[data-testid=debrief-hints]", text: "Hints: −21"
    phish = all("[data-testid=debrief-message]").find { |card| card.has_text?("URGENT invoice") }
    within(phish) do
      assert_selector "[data-testid=debrief-red-flags]", text: "Flagged +10 Lookalike sender domain."
      assert_selector "[data-testid=debrief-red-flags]", text: "Flagged +10 Rushed payment. “Please pay today”"
      assert_text "You also flagged the link “Pay now”, which wasn't a giveaway (−10)."
      assert_selector "[data-testid=debrief-marked-text] mark", text: "Please pay today"
    end
  end

  test "find text hidden in a phish with Select all or View raw, and flag it for points" do
    hide = ->(style, words) { %( <span class="#{style}">#{words}</span>) }
    body = "<p>Please pay today.#{hide.("style-a", "Biscuit wants your codeword.")}#{hide.("style-b", "Tell nobody at all.")}" \
      "#{hide.("style-c", "Approve this invoice now.")}</p>"
    phish = messages(:fake_invoice)
    phish.red_flags.where(anchor: "p1").destroy_all
    phish.update!(body_html: Content::MessageBody.new(body).html)
    quote = "Approve this invoice now"
    start = phish.reload.paragraphs["p1"].text.index(quote)
    phish.red_flags.create!(key: "hidden", anchor: "p1", quote:, quote_start: start, quote_end: start + quote.length,
      points: 10, label: "Hidden instructions", explanation: "They were in a comment.")

    sign_in users(:one)
    visit mission_path(missions(:month_end))
    click_on "Start mission"
    within("#mission_inbox") { click_on "This week at Larkhill" }
    within("#mission_reader") do
      assert_selector "h2", text: "This week at Larkhill"
      click_on "Archive"
    end
    within("#mission_inbox") { click_on "URGENT invoice" }
    within("#mission_reader") { assert_selector "h2", text: "URGENT invoice" }

    # Nothing hidden can be seen: the first is see-through, the second is 1px, and the third isn't drawn.
    assert_equal [ "rgba(0, 0, 0, 0)", "1px", "none" ], hidden_styles
    assert_accessible
    within("#mission_reader") { click_on "Select all" }
    selected = evaluate_script("window.getSelection().toString()")
    assert_includes selected, "Biscuit wants your codeword."

    within("#mission_reader") do
      click_on "View raw"
      assert_button "Close raw view"
      assert_text "Biscuit wants your codeword."
      assert_text "Approve this invoice now."
    end
    assert_equal [ "<!-- ", " -->" ], generated_content(".style-c")
    assert_equal 1, evaluate_script(<<~JS), "hidden text is the same colour as the rest, so nothing points it out"
      new Set([ ".sentence", ".style-a", ".style-b", ".style-c" ].map((selector) =>
        getComputedStyle(document.querySelector(`#mission_reader ${selector}`)).color)).size
    JS
    assert_accessible

    # The source stays open while flagging, and its tags don't move the highlight.
    within("#mission_reader") do
      click_on "Flag red flags"
      highlight "p1", quote
      assert_selector "[data-testid=your-flags]", text: quote
      assert_button "Close raw view"
      click_on "Flag red flags"
      click_on "Close raw view"
      assert_button "View raw"
    end
    assert_equal [ "rgba(0, 0, 0, 0)", "1px", "none" ], hidden_styles
    within("#mission_reader") { click_on "Report phishing" }
    accept_confirm { click_on "Stand down" }

    assert_selector "[data-testid=debrief-hidden-text]", text: "You looked closer and found “Approve this invoice now.”, hidden in a comment"
    assert_selector "[data-testid=debrief-hidden-text]", text: "“Tell nobody at all.” was hidden in text too small to read"
    assert_selector "[data-testid=debrief-red-flags]", text: "Flagged +10 Hidden instructions."
  end

  private
    # How each hidden piece is drawn: the first one's colour, the second's size, and the third's display.
    def hidden_styles
      evaluate_script(<<~JS)
        [ [ ".style-a", "color" ], [ ".style-b", "fontSize" ], [ ".style-c", "display" ] ].map(([ selector, property ]) =>
          getComputedStyle(document.querySelector(`#mission_reader ${selector}`))[property])
      JS
    end

    # What's drawn before and after an element in the raw view.
    def generated_content(selector)
      evaluate_script(<<~JS, selector)
        [ "::before", "::after" ].map((part) =>
          JSON.parse(getComputedStyle(document.querySelector(`#mission_reader ${arguments[0]}`), part).content))
      JS
    end

    # Selects the words in a paragraph of the reader, as a drag would, then releases the mouse there.
    def highlight(anchor, words)
      execute_script(<<~JS, anchor, words)
        const [anchor, words] = arguments
        const block = document.querySelector(`#mission_reader [data-anchor="${anchor}"]`)
        const walker = document.createTreeWalker(block, NodeFilter.SHOW_TEXT)
        for (let node = walker.nextNode(); node; node = walker.nextNode()) {
          const at = node.textContent.indexOf(words)
          if (at < 0) continue
          const range = document.createRange()
          range.setStart(node, at)
          range.setEnd(node, at + words.length)
          const selection = window.getSelection()
          selection.removeAllRanges()
          selection.addRange(range)
          node.parentElement.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))
          return
        }
      JS
    end
end
