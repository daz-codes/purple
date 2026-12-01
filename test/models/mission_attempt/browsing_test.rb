require "test_helper"

class MissionAttempt::BrowsingTest < ActiveSupport::TestCase
  setup do
    @attempt = MissionAttempt.start(user: users(:one), mission: missions(:month_end))
  end

  test "visiting a link opens it in a tab, and closing the tab is logged" do
    @attempt.visit(links(:real_invoice_link))

    assert_equal messages(:real_invoice), @attempt.current_tab.message
    assert_equal({ "link" => "l1" }, @attempt.actions.last.result)

    @attempt.close_tab
    assert_nil @attempt.current_tab
    assert_equal "close_landing", @attempt.actions.last.kind
  end

  test "a new link replaces the open tab" do
    @attempt.archive(messages(:newsletter))
    @attempt.visit(links(:real_invoice_link))
    @attempt.visit(links(:fake_invoice_link))

    assert_equal messages(:fake_invoice), @attempt.current_tab.message
  end

  test "links in messages that haven't arrived or were dealt with can't be visited" do
    assert_raises(MissionAttempt::Rejected, match: /isn't in your inbox/) { @attempt.visit(links(:fake_invoice_link)) }

    @attempt.archive(messages(:newsletter))
    @attempt.report(messages(:fake_invoice))
    assert_raises(MissionAttempt::Rejected, match: /already dealt with/) { @attempt.visit(links(:fake_invoice_link)) }
  end

  test "every attachment asks before it opens, and opening it closes it, genuine or not" do
    @attempt.archive(messages(:newsletter))

    { real_invoice: "open_file", fake_invoice: "run_download" }.each do |message, kind|
      @attempt.open_attachment(messages(message), "a1")
      assert_equal [ "download", "Open file" ], [ @attempt.current_tab.landing, @attempt.current_tab.button ]

      @attempt.run_download
      assert_equal kind, @attempt.actions.last.kind
      assert_nil @attempt.current_tab
    end
  end

  test "opening a genuine attachment isn't doing what its message asked, and scores nothing" do
    before = @attempt.scorecard.message_result_for("real_invoice").points
    @attempt.open_attachment(messages(:real_invoice), "a1")
    @attempt.run_download

    result = @attempt.scorecard.message_result_for("real_invoice")
    assert_not result.done?
    assert_not result.compromised?
    assert_equal before, result.points
  end

  test "only a message's own attachments open" do
    assert_raises(MissionAttempt::Rejected, match: /attachment isn't there/) { @attempt.open_attachment(messages(:real_invoice), "a9") }
  end

  test "opening the page that's already open is refused, so a double-click is logged once" do
    @attempt.visit(links(:real_invoice_link))
    assert_raises(MissionAttempt::Rejected, match: /already open/) { @attempt.visit(links(:real_invoice_link)) }
  end

  test "dealing with a message closes its tab, so nothing more can be done on that page" do
    @attempt.archive(messages(:newsletter))
    @attempt.visit(links(:fake_invoice_link))
    @attempt.report(messages(:fake_invoice))

    assert_nil @attempt.current_tab
    assert_raises(MissionAttempt::Rejected, match: /no sign-in page/) { @attempt.submit_credentials }
  end

  test "a tab whose link a re-import removed is gone, rather than breaking the page" do
    @attempt.visit(links(:real_invoice_link))
    links(:real_invoice_link).destroy!

    assert_nil @attempt.reload.current_tab
  end

  test "there's nothing to close when no tab is open" do
    assert_raises(MissionAttempt::Rejected, match: /no page open/) { @attempt.close_tab }
  end
end
