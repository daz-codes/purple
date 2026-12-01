require "test_helper"

class MissionAttempts::Messages::SourcesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @attempt = MissionAttempt.start(user: users(:one), mission: missions(:month_end))
    @attempt.archive(messages(:newsletter))
    sign_in_as users(:one)
  end

  test "opens and closes the source, without changing the message's text or markup" do
    @attempt.read(messages(:real_invoice))
    get mission_attempt_path(@attempt)
    body = css_select(".message-body").inner_html

    post source_path(:real_invoice), as: :turbo_stream
    assert_response :success
    get mission_attempt_path(@attempt)
    assert_equal body, css_select(".message-body.message-source").inner_html

    delete source_path(:real_invoice), as: :turbo_stream
    assert_response :success
    get mission_attempt_path(@attempt)
    assert_select ".message-source", count: 0
  end

  test "the tools are the same on a genuine message and a phish" do
    tools = %i[ real_invoice fake_invoice ].map do |key|
      @attempt.read(messages(key))
      get mission_attempt_path(@attempt)
      assert_select "#mission_reader button", text: "Select all", count: 1
      css_select("#mission_reader button").map { |button| button.text.squish } & [ "Select all", "View raw", "Close raw view" ]
    end

    assert_equal [ [ "Select all", "View raw" ] ] * 2, tools
  end

  private
    def source_path(key)
      mission_attempt_message_source_path(@attempt, @attempt.message_ref(messages(key)))
    end
end
