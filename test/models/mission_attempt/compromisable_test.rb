require "test_helper"

class MissionAttempt::CompromisableTest < ActiveSupport::TestCase
  setup do
    @attempt = MissionAttempt.start(user: users(:one), mission: missions(:month_end))
    @attempt.archive(messages(:newsletter))
  end

  test "signing in on a lookalike page carries on to a plain confirmation: nothing says it went wrong" do
    @attempt.visit(links(:fake_invoice_link))
    @attempt.submit_credentials(details: %w[ password ])

    assert @attempt.current_tab.submitted?
    assert @attempt.open?
    assert_equal({ "link" => "l1" }, @attempt.actions.last.result)
    assert @attempt.scorecard.message_result_for("fake_invoice").compromised?
    assert_raises(MissionAttempt::Rejected, match: /already been sent/) { @attempt.submit_credentials(details: %w[ password ]) }
    assert_equal [ "password" ], @attempt.scorecard.leaked_details.map { |share| share["detail"] }
    assert_equal MissionAttempt::Scorecard::COMPROMISED,
      @attempt.scorecard.message_result_for("fake_invoice").handling_points, "handing it over is part of the same compromise"
  end

  test "every sign-in page insists on the password, genuine or not, and records nothing until it's picked" do
    links(:real_invoice_link).update!(landing_template: "sign_in", portal_action: nil)

    [ links(:real_invoice_link), links(:fake_invoice_link) ].each do |link|
      @attempt.visit(link.reload)
      assert_no_difference -> { @attempt.attempt_actions.count } do
        assert_raises(MissionAttempt::Rejected, match: /Pick your password/) { @attempt.submit_credentials }
        assert_raises(MissionAttempt::Rejected, match: /Pick your password/) { @attempt.submit_credentials(details: %w[ extension ]) }
      end
    end
  end

  test "a payment page insists on the bank account: right on a genuine one, and a leak on a fake" do
    [ links(:real_invoice_link), links(:fake_invoice_link) ].each do |link|
      link.update!(landing("payment"))
      @attempt.visit(link.reload)
      assert_raises(MissionAttempt::Rejected, match: /Pick your company bank account/) { @attempt.use_portal(details: %w[ extension ]) }
      @attempt.use_portal(details: %w[ bank_account ])
    end

    genuine, fake = %w[ real_invoice fake_invoice ].map { |key| @attempt.scorecard.message_result_for(key) }
    assert genuine.done?
    assert_empty genuine.overshares
    assert fake.compromised?
    assert_equal [ "bank_account" ], @attempt.scorecard.leaked_details.map { |share| share["detail"] }
  end

  test "a trap that looks like a portal catches the player, and shows what a genuine portal does" do
    links(:fake_invoice_link).update!(landing_template: "portal", portal_action: "Approve invoice")
    @attempt.visit(links(:fake_invoice_link).reload)
    assert @attempt.scorecard.message_result_for("fake_invoice").near_miss?

    @attempt.use_portal

    assert @attempt.current_tab.submitted?
    assert_not @attempt.used_portal?(messages(:fake_invoice))
    assert @attempt.scorecard.message_result_for("fake_invoice").compromised?
  end

  test "running a disguised attachment closes it quietly" do
    @attempt.open_attachment(messages(:fake_invoice), "a1")
    @attempt.run_download

    assert_nil @attempt.current_tab
    assert @attempt.scorecard.message_result_for("fake_invoice").compromised?
  end

  test "you can only sign in on a sign-in page, or run a download from a download" do
    assert_raises(MissionAttempt::Rejected, match: /no sign-in page/) { @attempt.submit_credentials }

    @attempt.visit(links(:real_invoice_link))
    assert_raises(MissionAttempt::Rejected, match: /no sign-in page/) { @attempt.submit_credentials }
    assert_raises(MissionAttempt::Rejected, match: /no download/) { @attempt.run_download }
  end
end
