require "test_helper"

class MissionAttempts::Messages::AssistantInputsControllerTest < ActionDispatch::IntegrationTest
  setup do
    missions(:month_end).messages.each { |message| message.update!(summary: "A summary.") }
    @attempt = MissionAttempt.start(user: users(:one), mission: missions(:month_end))
    @attempt.archive(messages(:newsletter))
    @attempt.read(messages(:fake_invoice))
    sign_in_as users(:one)
  end

  test "shows what the assistant read, once the player has asked for a summary" do
    @attempt.ask_assistant(messages(:fake_invoice))
    show_input

    assert_response :success
    assert_select "turbo-stream[target=mission_reader] template [data-testid=assistant-input]", text: /Please pay today/
  end

  test "what it read can't be seen before asking" do
    show_input

    assert_response :unprocessable_content
    assert_no_match(/assistant-input/, response.body)
  end

  test "only the attempt's owner can see it" do
    @attempt.ask_assistant(messages(:fake_invoice))
    sign_in_as users(:two)
    show_input

    assert_response :not_found
  end

  private
    def show_input
      post mission_attempt_message_assistant_input_path(@attempt, @attempt.message_ref(messages(:fake_invoice))), as: :turbo_stream
    end
end
