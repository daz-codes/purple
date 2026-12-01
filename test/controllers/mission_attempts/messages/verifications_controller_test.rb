require "test_helper"

class MissionAttempts::Messages::VerificationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @attempt = MissionAttempt.start(user: users(:one), mission: missions(:month_end))
    sign_in_as users(:one)
  end

  test "calling someone from the directory shows what they said" do
    @attempt.read(messages(:real_invoice))
    post mission_attempt_message_verification_path(@attempt, @attempt.message_ref(messages(:real_invoice))), as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[target=mission_reader] template [data-testid=verify-result]", text: /Tidemark confirm they sent it/
  end

  test "calling twice is refused" do
    @attempt.verify_sender(messages(:real_invoice))
    post mission_attempt_message_verification_path(@attempt, @attempt.message_ref(messages(:real_invoice))), as: :turbo_stream

    assert_response :unprocessable_content
    assert_select "turbo-stream[target=mission_notice] template", text: "You've already called someone from the directory about this."
  end
end
