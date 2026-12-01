require "test_helper"

class MissionAttempts::Messages::SummariesControllerTest < ActionDispatch::IntegrationTest
  setup do
    missions(:month_end).messages.each { |message| message.update!(summary: "SUMMARY #{message.position}", suggestion: "SUGGESTION #{message.position}") }
    @attempt = MissionAttempt.start(user: users(:one), mission: missions(:month_end))
    @attempt.archive(messages(:newsletter))
    sign_in_as users(:one)
  end

  test "no summary or suggestion reaches the page until the player asks, and then only that message's" do
    @attempt.read(messages(:fake_invoice))
    get mission_attempt_path(@attempt)
    assert_no_match(/SUMMARY|SUGGESTION/, response.body)

    post mission_attempt_message_summary_path(@attempt, ref(:fake_invoice)), as: :turbo_stream
    assert_response :success
    assert_equal [ "SUMMARY 3", "SUGGESTION 3" ], response.body.scan(/(?:SUMMARY|SUGGESTION) \d/).uniq

    post mission_attempt_message_assistant_input_path(@attempt, ref(:fake_invoice)), as: :turbo_stream
    assert_select "turbo-stream[target=mission_reader] template [data-testid=assistant-input]", text: /Please pay today/
  end

  test "it's offered the same way on a genuine message and a phish" do
    offered = %i[ real_invoice fake_invoice ].map do |key|
      @attempt.read(messages(key))
      get mission_attempt_path(@attempt)
      css_select("[data-testid=assistant]").to_html.gsub(ref(key), "REF").gsub(/name="authenticity_token" value="[^"]*"/, "")
    end

    assert_includes offered.first, "Summarise this"
    assert_equal(*offered)
  end

  test "what it read can't be seen before asking" do
    post mission_attempt_message_assistant_input_path(@attempt, ref(:real_invoice)), as: :turbo_stream
    assert_response :unprocessable_content
  end

  private
    def ref(key) = @attempt.message_ref(messages(key))
end
