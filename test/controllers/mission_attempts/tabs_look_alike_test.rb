require "test_helper"

# Phase 2's rule: no tell in the presentation. For every page with a button, a genuine one and a trap
# with the same address and the same text must be the same page, before and after it's pressed.
class MissionAttempts::TabsLookAlikeTest < ActionDispatch::IntegrationTest
  MOVES = {
    Link::SUBMIT_TEMPLATES => :mission_attempt_tab_portal_submission_path,
    Link::SIGN_IN_TEMPLATES => :mission_attempt_tab_sign_in_path,
    Link::RUN_TEMPLATES => :mission_attempt_tab_download_run_path
  }.freeze

  setup do
    sign_in_as users(:one)
    @attempt = MissionAttempt.start(user: users(:one), mission: missions(:month_end))
    @attempt.archive(messages(:newsletter))
  end

  Link::ACTION_TEMPLATES.each do |template|
    test "a genuine #{template} page and a trap are the same page, before and after its button is pressed" do
      genuine = pages(links(:real_invoice_link), template, "portal")
      assert_equal genuine, pages(links(:fake_invoice_link), template, "bait_landing")
      assert_equal genuine, pages(links(:fake_invoice_link), template, "malware")

      assert_includes genuine.first, CGI.escapeHTML(Link::BUTTONS.fetch(template, "Approve invoice"))
    end
  end

  private
    # What the in-game browser shows when the link is opened, and then once its button is pressed. Each
    # call starts again from a new attempt, so the only difference left is whether the page is a trap.
    def pages(link, template, outcome)
      @attempt.stand_down unless @attempt.finished?
      @attempt = MissionAttempt.start(user: users(:one), mission: missions(:month_end))
      @attempt.archive(messages(:newsletter))
      link.update!(outcome:, actual_url: "https://portal.larkhill.example/page", **landing(template))
      @attempt.visit(link.reload)

      get mission_attempt_path(@attempt)
      assert_response :success
      opened = browser_html
      path = MOVES.find { |templates, _| template.in?(templates) }.last
      post public_send(path, @attempt), params: { details: [ Link::REQUIRED_DETAILS[template] ].compact }
      assert_redirected_to mission_attempt_path(@attempt)
      follow_redirect!
      [ opened, browser_html ]
    end

    # Without what's different in every attempt: its token, the open message's opaque ref (in the
    # bookmarks bar), its persona's details and the CSRF tokens.
    def browser_html
      html = css_select("#mission_browser").to_html
      html = html.gsub(/name="authenticity_token" value="[^"]*"/, "").gsub(@attempt.token, "TOKEN")
      html = html.gsub(@attempt.message_ref(@attempt.reload.current_tab.message), "REF") if @attempt.reload.current_tab
      @attempt.persona.details.each_value { |value| html = html.gsub(value, "DETAIL") }
      html
    end
end
