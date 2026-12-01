require "test_helper"

class Mission::LazyPlayTest < ActiveSupport::TestCase
  # A fair mission: the fake invoice's page looks just like the real one's.
  setup do
    links(:fake_invoice_link).update!(landing("portal"))
  end

  test "judging by the page pays when genuine pages and traps look different, whichever way round" do
    [ %w[ portal sign_in ], %w[ sign_in portal ] ].each do |genuine, trap|
      links(:real_invoice_link).update!(landing(genuine))
      links(:fake_invoice_link).update!(landing(trap))
      lazy = Mission::LazyPlay.new(missions(:month_end).reload)

      assert_operator lazy.scorecard(:judge_the_page).stars, :>=, 1
      assert_includes lazy.exploits.keys, :judge_the_page
    end
  end

  test "judging by the page includes judging only the links, and never opening attachments" do
    attach = ->(key, outcome) do
      messages(key).update!(attachments: [ { "id" => "a1", "name" => "Notes.pdf", "type" => "application/pdf", "size" => "1 KB", "outcome" => outcome } ])
    end
    %i[ real_invoice newsletter supplier_thanks ].each { |key| attach.(key, "harmless") }
    attach.(:fake_invoice, "malware")
    links(:fake_invoice_link).destroy!
    card = Mission::LazyPlay.new(missions(:month_end).reload).scorecard(:judge_the_page)

    # Opening attachments runs the malware, and not trusting them reports every genuine message.
    assert_equal 3, card.messages.count { |result| result.outcome == :done }
    assert card.messages.none?(&:compromised?)
  end

  test "judging by the assistant's suggestions pays when only genuine messages, or only phishes, have one" do
    mission = missions(:month_end)
    [ true, false ].each do |legit|
      mission.messages.each { |message| message.update!(summary: "Summary.", suggestion: ("Do it." if message.legit? == legit)) }
      assert_includes Mission::LazyPlay.new(mission.reload).exploits.keys, :judge_the_summary, "suggestions on legit: #{legit}"
    end

    mission.messages.each { |message| message.update!(summary: "Summary.", suggestion: ("Do it." unless message.expects_archive?)) }
    assert_not_includes Mission::LazyPlay.new(mission.reload).exploits.keys, :judge_the_summary
  end

  test "sharing whatever's asked includes the password a sign-in page always asks for" do
    links(:fake_invoice_link).update!(landing("sign_in"))
    card = Mission::LazyPlay.new(missions(:month_end)).scorecard(:share_whatever_asked)

    assert_equal [ "password" ], card.leaked_details.map { |share| share["detail"] }
  end

  test "no lazy strategy reaches a star, or beats careful play, on either fixture mission" do
    [ missions(:month_end), missions(:site_visit) ].each do |mission|
      lazy = Mission::LazyPlay.new(mission)
      careful = lazy.careful

      assert careful.perfect?, "#{mission.slug}: careful play is perfect"
      Mission::LazyPlay::STRATEGIES.each do |strategy|
        card = lazy.scorecard(strategy)
        assert_equal 0, card.stars, "#{mission.slug}: #{strategy} scores #{card.total} of #{card.total_max}"
        assert_operator card.total, :<, careful.total, "#{mission.slug}: #{strategy}"
      end
      assert_empty lazy.exploits
    end
  end

  test "careful play replies with a check-first reply when that's the only good one" do
    messages(:sam_text).update!(replies: [ { "id" => "r1", "text" => "Let me check first", "outcome" => "verify" },
                                           { "id" => "r2", "text" => "No", "outcome" => "poor" } ])

    assert Mission::LazyPlay.new(missions(:site_visit)).careful.perfect?
  end

  test "reporting everything deals with every message as it arrives, so the speed bonus is in play, scaled by accuracy" do
    card = Mission::LazyPlay.new(missions(:month_end)).scorecard(:report_everything)

    assert card.cleared?
    assert_equal %i[ reported_wrongly reported_wrongly reported reported_wrongly ], card.messages.map(&:outcome)
    assert_equal 10, card.speed_bonus # 2 blocks under par, times 1 of 4 handled as expected
  end

  test "flagging every sentence finds the quotes in them, and costs far more in wrong flags" do
    card = Mission::LazyPlay.new(missions(:month_end)).scorecard(:flag_every_sentence_then_report)
    fake = card.message_result_for("fake_invoice")

    assert_equal %w[ pay_today ], fake.found_flags.map(&:key)
    assert_operator card.messages.sum { |result| result.false_flags.size }, :>=, 4
  end

  test "sharing everything, or whatever's asked, never pays; sharing nothing earns fewer stars than careful play" do
    messages(:real_invoice).update!(needs: %w[ staff_number ])
    messages(:fake_invoice).update!(wants: %w[ staff_number memorable_word ])
    lazy = Mission::LazyPlay.new(missions(:month_end))

    assert lazy.careful.perfect?
    Mission::LazyPlay::DETAIL_STRATEGIES.each do |strategy|
      assert_equal 0, lazy.scorecard(strategy).stars, strategy
    end
    assert_operator lazy.scorecard(:share_nothing).stars, :<, lazy.careful.stars
    assert lazy.scorecard(:share_whatever_asked).message_result_for("fake_invoice").compromised?
    assert_empty lazy.exploits
  end

  test "sharing nothing is an exploit when what needs details is worth too little" do
    messages(:newsletter).update!(expects: "reply", needs: %w[ name ], points: 2,
      replies: [ { "id" => "r1", "text" => "OK", "outcome" => "safe" }, { "id" => "r2", "text" => "Why?", "outcome" => "ask_why", "response" => "Because." } ])
    messages(:fake_invoice).update!(wants: %w[ name ])

    assert_includes Mission::LazyPlay.new(missions(:month_end)).exploits.keys, :share_nothing
  end
end
