require "test_helper"

class MissionAttempts::Tabs::SignInsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @attempt = MissionAttempt.start(user: users(:one), mission: missions(:month_end))
    @attempt.archive(messages(:newsletter))
    @attempt.visit(links(:fake_invoice_link))
    sign_in_as users(:one)
  end

  test "the sign-in form has nowhere to type: the password is a chip" do
    get mission_attempt_path(@attempt)

    sign_in_form = "dialog form[action='#{mission_attempt_tab_sign_in_path(@attempt)}']"
    assert_select "#{sign_in_form} select[name='details[]'] option[value=password]", text: "Password: #{@attempt.persona.password}"
    assert_select "#{sign_in_form} input:not([name=authenticity_token]), #{sign_in_form} textarea", count: 0
  end

  test "signing in carries on to the same plain confirmation a real portal shows, and records nothing typed" do
    post mission_attempt_tab_sign_in_path(@attempt), params: { password: "hunter2-would-be-ignored", details: %w[ password ] }, as: :turbo_stream

    assert_response :success
    assert_select "[role=alert]", count: 0
    assert_select "turbo-stream[target=mission_browser] template dialog [role=status]", text: /that's been submitted/
    assert @attempt.reload.scorecard.message_result_for("fake_invoice").compromised?
    assert @attempt.open?
    assert_not_includes @attempt.attempt_actions.to_json, "hunter2"
  end
end
