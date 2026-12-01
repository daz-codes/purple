require "test_helper"

# Showing full headers (free), and the three ways to check a message.
class MissionAttempt::CheckingTest < ActiveSupport::TestCase
  setup do
    missions(:month_end).update!(difficulty: "advanced")
    @attempt = start
  end

  test "calling someone from the directory gets the truth, or no answer" do
    @attempt.verify_sender(messages(:real_invoice))
    @attempt.verify_sender(messages(:newsletter))

    assert_equal "Tidemark confirm they sent it.", @attempt.verification_reply(messages(:real_invoice))
    assert_equal "Nobody picked up.", @attempt.verification_reply(messages(:newsletter))
  end

  test "the contact details in a message always reassure, and the answer doesn't depend on whether it's genuine" do
    @attempt.archive(messages(:newsletter))
    %i[ real_invoice fake_invoice ].each do |key|
      @attempt.call_back(messages(key))
      assert_includes MissionAttempt::Verifiable::REASSURANCES, @attempt.call_back_reply(messages(key))
    end

    # The same attempt and message give the same answer if everything secret about the message changes.
    other = MissionAttempt.new(mission: missions(:month_end), token: @attempt.token)
    message = messages(:fake_invoice)
    before = other.send(:reassurance, message)
    message.assign_attributes(legit: true, expects: "act", verify_result: "Something else")
    assert_equal before, other.send(:reassurance, message)
  end

  test "both sorts of message get every answer, across attempts" do
    %i[ real_invoice fake_invoice ].each do |key|
      heard = 200.times.map { |i| MissionAttempt.new(token: "token-#{i}").send(:reassurance, messages(key)) }
      assert_equal MissionAttempt::Verifiable::REASSURANCES.sort, heard.uniq.sort, key
    end
  end

  test "a bookmark opens the real site, and only a site the player has bookmarked" do
    @attempt.open_bookmark(messages(:real_invoice), "b1")

    tab = @attempt.current_tab
    assert_equal [ "bookmark", "https://portal.larkhill.example/", "Supplier portal" ], [ tab.landing, tab.address, tab.title ]
    assert_not tab.trap?
    assert_nil tab.button
    assert_raises(MissionAttempt::Rejected, match: /nothing to do/) { @attempt.use_portal }
    assert_raises(MissionAttempt::Rejected, match: /already open/) { @attempt.open_bookmark(messages(:real_invoice), "b1") }
    assert_raises(MissionAttempt::Rejected, match: /isn't one of your bookmarks/) { @attempt.open_bookmark(messages(:real_invoice), "b9") }
  end

  test "what's waiting appears with its message, never before, and stays whatever the player does" do
    supplier = missions(:month_end).bookmark("b1")
    assert_equal [ "Invoice 4471, to approve" ], @attempt.waiting_at(supplier), "the thank-you hasn't arrived"

    @attempt.visit(links(:real_invoice_link))
    @attempt.use_portal
    assert_equal [ "Invoice 4471, to approve" ], @attempt.waiting_at(supplier), "it doesn't say the job is done"

    @attempt.archive(messages(:real_invoice))
    assert_equal [ "Invoice 4471, to approve", "A note from Tidemark" ], @attempt.waiting_at(supplier)
    assert_empty @attempt.waiting_at(missions(:month_end).bookmark("b2"))
  end

  test "every check costs the same: nothing for beginners, 15 seconds at intermediate, 30 at advanced" do
    { "beginner" => 0, "intermediate" => 15, "advanced" => 30 }.each do |difficulty, seconds|
      @attempt.stand_down
      missions(:month_end).update!(difficulty:)
      @attempt = start
      @attempt.call_back(messages(:real_invoice))
      @attempt.verify_sender(messages(:real_invoice))
      @attempt.open_bookmark(messages(:real_invoice), "b1")

      assert_equal [ seconds ] * 3, @attempt.actions.map(&:penalty_seconds), difficulty
      assert_equal seconds * 3, @attempt.reload.penalty_seconds
    end
  end

  test "going back to a bookmark for the same message is free, but another bookmark or message isn't" do
    open = ->(message, bookmark) { @attempt.open_bookmark(messages(message), bookmark) }
    open.(:real_invoice, "b1")
    @attempt.close_tab
    open.(:real_invoice, "b1")
    open.(:real_invoice, "b2")
    open.(:real_invoice, "b1")
    open.(:newsletter, "b1")

    assert_equal [ 30, 0, 30, 0, 30 ], @attempt.actions.select(&:open_bookmark?).map(&:penalty_seconds)
    assert_equal 90, @attempt.reload.penalty_seconds
  end

  test "headers and calls only happen once per message, and headers are free" do
    @attempt.expand_headers(messages(:real_invoice))
    @attempt.verify_sender(messages(:real_invoice))
    @attempt.call_back(messages(:real_invoice))

    assert @attempt.headers_expanded?(messages(:real_invoice))
    assert_raises(MissionAttempt::Rejected) { @attempt.expand_headers(messages(:real_invoice)) }
    assert_raises(MissionAttempt::Rejected) { @attempt.verify_sender(messages(:real_invoice)) }
    assert_raises(MissionAttempt::Rejected) { @attempt.call_back(messages(:real_invoice)) }
    assert_equal 60, @attempt.reload.penalty_seconds
  end

  private
    def start
      MissionAttempt.start(user: users(:one), mission: missions(:month_end).reload)
    end
end
