require "test_helper"

class MissionAttempt::PortalsTest < ActiveSupport::TestCase
  setup do
    @attempt = MissionAttempt.start(user: users(:one), mission: missions(:month_end))
  end

  test "pressing the button on a portal page does what the message asked, and the page says only that it was sent" do
    @attempt.visit(links(:real_invoice_link))
    assert_equal "Approve invoice", @attempt.current_tab.button

    @attempt.use_portal

    assert @attempt.used_portal?(messages(:real_invoice))
    assert @attempt.current_tab.submitted?
    assert_raises(MissionAttempt::Rejected, match: /already been sent/) { @attempt.use_portal }
  end

  test "signing in to a genuine page does what the message asked, and isn't a compromise" do
    links(:real_invoice_link).update!(landing_template: "sign_in", portal_action: nil)
    @attempt.visit(links(:real_invoice_link).reload)
    assert_raises(MissionAttempt::Rejected, match: /nothing to do/) { @attempt.use_portal }

    @attempt.submit_credentials(details: %w[ password ])

    assert @attempt.current_tab.submitted?, "the page carries on just as a lookalike does"
    assert @attempt.used_portal?(messages(:real_invoice))
    result = @attempt.scorecard.message_result_for("real_invoice")
    assert_not result.compromised?
    assert_not result.near_miss?
    assert_empty result.overshares
    assert_equal messages(:real_invoice).points, result.handling_points
  end

  test "opening a genuine download does what the message asked, and closes just as malware does" do
    links(:real_invoice_link).update!(landing_template: "download", portal_action: nil)
    @attempt.visit(links(:real_invoice_link).reload)
    @attempt.run_download

    assert_nil @attempt.current_tab
    assert @attempt.used_portal?(messages(:real_invoice))
    assert_not @attempt.scorecard.message_result_for("real_invoice").compromised?
  end

  test "there's only something to do on a portal page" do
    assert_raises(MissionAttempt::Rejected, match: /nothing to do/) { @attempt.use_portal }

    @attempt.open_attachment(messages(:real_invoice), "a1")
    assert_raises(MissionAttempt::Rejected, match: /nothing to do/) { @attempt.use_portal }
  end
end
