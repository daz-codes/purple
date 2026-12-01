require "test_helper"

class DebriefsHelperTest < ActionView::TestCase
  include MissionAttemptsHelper # flag_label, channel names

  setup do
    @mission = missions(:month_end)
  end

  test "a reported phish is praised" do
    assert_includes story("fake_invoice", archive("newsletter"), action("report_message", "fake_invoice")).join,
      "This was a phish and you reported it. Well done"
  end

  test "running a disguised attachment says what it was, that nothing seemed to happen, and what to do next time" do
    file = { "attachment" => "a1" }
    result = result("fake_invoice", archive("newsletter"), action("open_attachment", "fake_invoice", result: file),
      action("run_download", "fake_invoice", result: file))

    assert_equal [ "Phish: you fell for it", :bad ], debrief_verdict(result)
    assert_includes debrief_story(result).join, "You opened Remittance_4471.pdf.exe. Nothing seemed to happen, but it wasn't a document"
    assert_includes debrief_lessons(result).join, "one that ends in .exe is a program"
    assert_includes debrief_verification(result), "Tidemark haven't changed their bank details."
  end

  test "signing in on a lookalike page names the page, and that it only said submitted" do
    link = { "link" => "l1" }
    result = result("fake_invoice", archive("newsletter"), action("click_link", "fake_invoice", result: link),
      action("submit_credentials", "fake_invoice", result: link))

    assert_includes debrief_story(result).join, "fake sign-in page at larkhill-portal.example.net. It just said “submitted”"
    assert_includes debrief_lessons(result).join, "A padlock only means the connection is encrypted"
  end

  test "pressing the button on a fake portal names the button, and never mentions a password" do
    links(:fake_invoice_link).update!(landing_template: "portal", portal_action: "Approve invoice")
    link = { "link" => "l1" }
    result = result("fake_invoice", archive("newsletter"), action("click_link", "fake_invoice", result: link),
      action("submit_credentials", "fake_invoice", result: link))

    assert_includes debrief_story(result).join, "You pressed “Approve invoice” on the fake page at larkhill-portal.example.net"
    assert_not_includes debrief_story(result).join, "password"
    assert_includes debrief_lessons(result).join, "A page that looks right proves nothing"
  end

  test "every trap says what went wrong on it, what coming close looked like, and what to do next time" do
    link = { "link" => "l1" }
    { "payment" => [ "You made a payment", /check the payee and amount/ ], "consent" => [ "You gave Larkhill Calendar access", /ask IT/ ],
      "human_check" => [ "You followed the steps", /never asks you to run or paste a command/ ],
      "popup" => [ "that was only a drawing", /Only trust the browser's own address bar/ ],
      "viewer" => [ "to see “Budget.xlsx”", /find the document/ ] }.each do |template, (story, lesson)|
      fake = links(:fake_invoice_link)
      fake.update!(outcome: template == "human_check" ? "malware" : "bait_landing", **landing(template))
      opened = action("click_link", "fake_invoice", result: link)
      pressed = action(template.in?(Link::RUN_TEMPLATES) ? "run_download" : "submit_credentials", "fake_invoice", result: link)
      @mission.reload

      caught = result("fake_invoice", archive("newsletter"), opened, pressed)
      assert_includes debrief_story(caught).join, story, template
      assert_match lesson, debrief_lessons(caught).join, template

      close_call = result("fake_invoice", archive("newsletter"), opened)
      assert_includes debrief_story(close_call).join, "closed it without pressing anything", template
    end
  end

  test "a sign-in page inside a file is described as one, with no address or malware" do
    messages(:fake_invoice).update!(attachments: [ { "id" => "a1", "name" => "Order_form.docm", "outcome" => "bait_landing",
      "landing_template" => "sign_in" } ])
    @mission.reload
    opened = action("open_attachment", "fake_invoice", result: { "attachment" => "a1" })
    caught = result("fake_invoice", archive("newsletter"), opened, action("submit_credentials", "fake_invoice", result: { "attachment" => "a1" }))
    close_call = result("fake_invoice", archive("newsletter"), opened)

    assert_includes debrief_story(caught).join, "entered a password on the fake sign-in page inside it"
    assert_includes debrief_story(close_call).join, "closed the fake sign-in page inside it without signing in"
    [ caught, close_call ].each do |result|
      assert_no_match(/encrypting|page at /, debrief_story(result).join)
      assert_includes debrief_lessons(result).join, "If one asks you to sign in, close it"
      assert_no_match(/padlock/i, debrief_lessons(result).join)
    end
  end

  test "an archived phish says it should have been reported" do
    assert_includes story("fake_invoice", archive("newsletter"), archive("fake_invoice")).join, "You archived it without reporting it."
  end

  test "a genuine message says what it needed, and whether the player did it" do
    assert_includes story("real_invoice", action("use_portal", "real_invoice")).join,
      "This was genuine and needed you to “Approve invoice” through its link. You did it, through its link."
    assert_includes story("real_invoice", archive("real_invoice")).join, "but you archived it without doing that (−20)"
    assert_includes story("newsletter").join, "It was still in your inbox when you stopped, which costs nothing"
    assert_includes story("real_invoice").join, "it was still in your inbox when you stopped (−20)"
    assert_includes story("real_invoice", action("report_message", "real_invoice")).join, "but you reported it. False alarms"
  end

  test "a genuine page whose button doesn't say what it's for is described by its task" do
    links(:real_invoice_link).update!(task: "Approve invoice #4471", **landing("sign_in"))
    @mission.reload

    assert_includes story("real_invoice", action("use_portal", "real_invoice")).join,
      "needed you to “Approve invoice #4471” through its link"
  end

  test "checks say what each channel was worth, and credit checking a high-stakes message first" do
    called = result("real_invoice", action("call_back", "real_invoice"), action("use_portal", "real_invoice"))
    assert_equal 1, debrief_checks(called).size
    assert_includes debrief_checks(called).first, "it told you nothing"

    opened = result("real_invoice", action("open_bookmark", "real_invoice", result: { "bookmark" => "b1" }), action("use_portal", "real_invoice"))
    assert_includes debrief_checks(opened).join, "You went to the Supplier portal yourself"
    assert_includes debrief_checks(opened).join, "You checked through a trusted channel before acting"

    irrelevant = result("real_invoice", action("open_bookmark", "real_invoice", result: { "bookmark" => "b2" }), action("use_portal", "real_invoice"))
    assert_empty debrief_checks(irrelevant)
  end

  test "each disguise says what it really was, then praises flagging it or says how to see it next time" do
    fake = messages(:fake_invoice)
    fake.red_flags.where(anchor: "p1").destroy_all
    fake.update!(body_html: Content::MessageBody.new("<p>Confirm your pass\u200Bword.</p>").html,
      attachments: [ { "id" => "a1", "name" => "invoice\u202Efdp.exe", "outcome" => "malware" } ])
    links(:fake_invoice_link).update!(actual_url: "https://xn--lrkhill-2fg.example/x", display_url: "l\u0430rkhill.example")
    fake.red_flags.create!(key: "name", anchor: "a1", points: 5, label: "Backwards", explanation: "It's a program.")
    @mission.reload

    word, link, name = debrief_tricks(result("fake_invoice", archive("newsletter"), action("view_raw", "fake_invoice"),
      action("flag_element", "fake_invoice", result: { "anchor" => "a1" })))
    assert_match(/“password” had invisible characters inside it.+View raw shows them\./, word)
    assert_match(/really goes to xn--lrkhill-2fg\.example\. View raw shows/, link)
    assert_match(/“invoiceexe\.pdf” was really a \.exe file.+You flagged it: well spotted\./, name)
  end

  test "a phish links to the Workshop target that shares the most of its techniques" do
    assert_equal targets(:month_end_target), debrief_workshop_target(messages(:fake_invoice))

    other = Target.create!(slug: "other", title: "Other", recon_brief: "x", budget: 9, position: 0, published: true, mission: missions(:site_visit))
    assert_equal targets(:month_end_target), debrief_workshop_target(messages(:fake_invoice)), "the list is only loaded once"
    @workshop_targets = [ other ]
    assert_nil debrief_workshop_target(messages(:fake_invoice)), "it shares none"
  end

  test "an urgent message done late says how long it took" do
    result = result("real_invoice", action("use_portal", "real_invoice", at: 13 * 60 + 5))

    assert_equal [ "Genuine: dealt with, but late", :warn ], debrief_verdict(result)
    assert_includes debrief_story(result).join, "within 10 minutes of arriving, and you took 13 min 05 s, so it earns half"

    checked = story("real_invoice", action("verify_sender", "real_invoice", at: 5, penalty: 30), action("use_portal", "real_invoice", at: 13 * 60 + 35))
    assert_includes checked.join, "you took 13 min 05 s", "time spent on checks isn't counted"
  end

  test "a message still to come says so" do
    assert_equal [ "Phish: still to come when you stopped", :neutral ], debrief_verdict(result("fake_invoice"))
    assert_includes story("supplier_thanks").join, "This was still on its way when you stopped."
  end

  test "replies: handing over a code, refusing, or replying poorly to a genuine message" do
    @mission = missions(:site_visit)
    gave = result("it_chat", archive("sam_text"), reply("it_chat", "compromise", "Here it is: 482 913"))
    assert_includes debrief_story(gave).join, "You replied “Here it is: 482 913”, handing over exactly what they asked for"
    assert_includes debrief_lessons(gave).join, "Never share a one-time code"

    refused = result("it_chat", archive("sam_text"), reply("it_chat", "safe", "No."))
    assert_includes debrief_story(refused).join, "gave them nothing they could use"

    poor = result("sam_text", reply("sam_text", "poor", "Sorry, no time today"), archive("sam_text"))
    assert_includes debrief_story(poor).join, "your reply, “Sorry, no time today”, didn't do what it asked"
  end

  test "a question says where its answer was, whether or not the player found it" do
    @mission = missions(:site_visit)
    right = result("sam_text", reply("sam_text", "safe", "Sure, see you there"), archive("sam_text"))
    assert_equal "You'd read carefully: the answer was in Larkhill IT's text: “ready to collect on Thursday”.", debrief_answer_source(right)

    wrong = result("sam_text", reply("sam_text", "poor", "Sorry, no time today"), archive("sam_text"))
    assert_match(/\AThe answer was in Larkhill IT's text: “ready to collect on Thursday”\. Messages often hold details/, debrief_answer_source(wrong))

    assert_nil debrief_answer_source(result("laptop_text", archive("laptop_text")))
  end

  test "a red flag that contradicts an earlier message quotes it" do
    assert_equal "Earlier, Larkhill IT told you: “We never ask for codes”", debrief_contradiction(red_flags(:code_request))
    assert_nil debrief_contradiction(red_flags(:pay_today))
  end

  test "the headline sums up the mission" do
    assert_equal "You reported 0 of 1 phish, dealt with 0 of 3 genuine messages, and spotted 0 of 2 red flags.", debrief_headline(scorecard)
  end

  test "the timeline describes each move with its time, and marks the ones that mattered" do
    card = scorecard
    assert_equal [ 65, "Reported “URGENT invoice”", :good ], debrief_timeline_entry(action("report_message", "fake_invoice", at: 65), card)
    assert_equal [ 70, "Checked “Invoice ready” using contact details you already had (+30 s)", :good ],
      debrief_timeline_entry(action("verify_sender", "real_invoice", at: 70, penalty: 30), card)
    assert_equal [ 5, "Archived “Invoice ready”", :warn ], debrief_timeline_entry(archive("real_invoice", at: 5), card)
    assert_equal "1:05", debrief_clock(65)
  end

  test "the timeline tells a flag from taking it off, and names highlighted words" do
    on = flag("fake_invoice", "p1", 0, 16)
    entries = debrief_timeline([ archive("newsletter"), on, on ], scorecard(archive("newsletter"), on, on))

    assert_equal "Flagged “Please pay today” in “URGENT invoice”", entries[1][1]
    assert_equal "Took the flag off “Please pay today” in “URGENT invoice”", entries[2][1]
  end

  test "red flags show whether they were found, and wrong flags are called out" do
    result = result("fake_invoice", archive("newsletter"), flag("fake_invoice", "from"), flag("fake_invoice", "subject"))

    assert_equal [ [ "lookalike", true ], [ "pay_today", false ] ], debrief_red_flags(result).map { |red_flag, found| [ red_flag.key, found ] }
    assert_equal "You also flagged the subject, which wasn't a giveaway (−10).", debrief_false_flags(result)
  end

  test "the message's text is marked with the player's highlights and the giveaways" do
    result = result("fake_invoice", archive("newsletter"), flag("fake_invoice", "p1", 18, 21))
    paragraphs = debrief_marked_paragraphs(result)

    assert_equal [ "Please pay today", "#{DebriefsHelper::MARK_CLASSES[:missed]} bg-transparent" ], paragraphs.first[0]
    assert_equal [ "Our", DebriefsHelper::MARK_CLASSES[:wrong] ], paragraphs.first[2]
    assert_empty debrief_marked_paragraphs(result("newsletter"))
  end

  test "how the mission ended" do
    attempt = MissionAttempt.start(user: users(:one), mission: @mission)
    attempt.stand_down

    assert_match(/\AYou stood down after \d+ s\./, debrief_ending(attempt, attempt.scorecard))
  end

  test "points and durations read naturally" do
    assert_equal [ "+30", "−10", "0" ], [ 30, -10, 0 ].map { |points| debrief_points(points) }
    assert_equal [ "45 s", "7 min 05 s" ], [ 45, 425 ].map { |seconds| debrief_duration(seconds) }
  end

  private
    def action(kind, target_key, at: 0, penalty: 0, result: {})
      AttemptAction.new(kind:, target_key:, at_seconds: at, penalty_seconds: penalty, result:)
    end

    def archive(key, at: 0)
      action("archive_message", key, at:)
    end

    def reply(key, outcome, text)
      action("send_reply", key, result: { "outcome" => outcome, "text" => text })
    end

    def flag(key, anchor, from = nil, to = nil)
      action("flag_element", key, result: MissionAttempt::Flag.new(anchor:, from:, to:).to_result)
    end

    def scorecard(*actions)
      MissionAttempt::Scorecard.new(mission: @mission, actions:)
    end

    def result(key, *actions)
      scorecard(*actions).message_result_for(key)
    end

    def story(key, *actions)
      debrief_story(result(key, *actions))
    end
end
