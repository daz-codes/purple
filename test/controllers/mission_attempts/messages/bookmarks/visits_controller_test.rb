require "test_helper"

class MissionAttempts::Messages::Bookmarks::VisitsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @attempt = MissionAttempt.start(user: users(:one), mission: missions(:month_end))
    @attempt.archive(messages(:newsletter))
    sign_in_as users(:one)
  end

  test "opening a bookmark shows the real site and what's waiting there, and nothing still to come" do
    post visit_path(:real_invoice, "b1"), as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[target=mission_browser] template dialog [data-testid=waiting]", text: /Invoice 4471, to approve/
    assert_no_match(/A note from Tidemark|settles|real_invoice|supplier_thanks/, response.body)
  end

  test "a bookmark shows exactly the same page whichever message it's opened from" do
    pages = %i[ real_invoice fake_invoice ].map do |key|
      post visit_path(key, "b1"), as: :turbo_stream
      page = css_select("turbo-stream[target=mission_browser] .overflow-y-auto").to_html
      @attempt.reload.close_tab
      page
    end

    assert_predicate pages.first, :present?
    assert_equal(*pages)
  end

  test "an unknown bookmark is refused" do
    post visit_path(:real_invoice, "b9"), as: :turbo_stream

    assert_response :unprocessable_content
  end

  test "every message offers the same checks" do
    offered = %i[ real_invoice fake_invoice ].map do |key|
      @attempt.read(messages(key))
      get mission_attempt_path(@attempt)
      css_select("[data-testid=checks]").to_html.gsub(@attempt.message_ref(messages(key)), "REF").gsub(/name="authenticity_token" value="[^"]*"/, "")
    end

    assert_includes offered.first, "Use the contact details in this message"
    assert_equal(*offered)
  end

  private
    def visit_path(key, bookmark)
      mission_attempt_message_bookmark_visit_path(@attempt, @attempt.message_ref(messages(key)), bookmark)
    end
end
