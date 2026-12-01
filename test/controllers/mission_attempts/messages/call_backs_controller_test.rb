require "test_helper"

class MissionAttempts::Messages::CallBacksControllerTest < ActionDispatch::IntegrationTest
  setup do
    @attempt = MissionAttempt.start(user: users(:one), mission: missions(:month_end))
    sign_in_as users(:one)
  end

  test "using the contact details in a message shows the answer, once" do
    @attempt.read(messages(:real_invoice))
    path = mission_attempt_message_call_back_path(@attempt, @attempt.message_ref(messages(:real_invoice)))
    post path, as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[target=mission_reader] template [data-testid=call-back-result]",
      text: /#{Regexp.escape(@attempt.reload.call_back_reply(messages(:real_invoice)))}/

    post path, as: :turbo_stream
    assert_response :unprocessable_content
  end
end
