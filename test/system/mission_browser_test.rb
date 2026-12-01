require "application_system_test_case"

# The in-game browser on the fixture month-end mission. The fake invoice (a lookalike sign-in link and a
# .pdf.exe) arrives once the newsletter has been archived.
class MissionBrowserTest < ApplicationSystemTestCase
  setup do
    sign_in users(:one)
    visit mission_path(missions(:month_end))
    click_on "Start mission"
    within("#mission_inbox") { click_on "This week at Larkhill" }
    within("#mission_reader") do
      assert_selector "h2", text: "This week at Larkhill"
      click_on "Archive"
    end
    within("#mission_inbox") { click_on "URGENT invoice" }
    within("#mission_reader") { assert_selector "h2", text: "URGENT invoice" }
  end

  test "a near miss: open the lookalike sign-in page, read the address bar and close the tab" do
    within("#mission_reader") { find(".fake-link", text: "Pay now").click }

    within("dialog") do
      assert_selector "[data-testid=address-bar]", text: "https://larkhill-portal.example.net/login"
      assert_no_selector "input[type=password], input[type=email], input[type=text]"
      assert_selector "label", text: "Password"
      assert_no_answers
      click_on "Close tab"
    end
    assert_no_selector "dialog"
  end

  test "signing in on the lookalike page looks just like a real portal: a plain confirmation, and no alarm" do
    within("#mission_reader") { find(".fake-link", text: "Pay now").click }

    within("dialog") do
      click_on "Sign in"
      assert_text "Pick your password first."
      pick_password
      click_on "Sign in"
      assert_text "that's been submitted"
    end
    assert_no_selector "[role=alert]"
    assert MissionAttempt.sole.scorecard.message_result_for("fake_invoice").compromised?
    assert_no_answers

    within("dialog") { click_on "Close tab" }
    within("#mission_reader") { click_on "Report phishing" }
    within("#mission_inbox") { assert_text "Reported (1)" }
  end

  test "a genuine sign-in page and a lookalike look the same, apart from the address, before and after signing in" do
    links(:real_invoice_link).update!(landing_template: "sign_in", portal_action: nil, task: "SECRET TASK")
    lookalike = sign_in_through("URGENT invoice", "Pay now", "larkhill-portal.example.net")
    genuine = sign_in_through(messages(:real_invoice).subject, "Review", "portal.larkhill.example")

    assert_equal lookalike, genuine
    assert_equal %w[ submit_credentials use_portal ],
      MissionAttempt.sole.attempt_actions.order(:id).pluck(:kind) & %w[ submit_credentials use_portal ]
  end

  test "every new kind of page can be used, is accessible, and says nothing about whether it's a trap" do
    { "viewer" => [ "Priya Nair shared a document with you", "Password" ],
      "popup" => [ "https://login.larkhill.example/", "Password" ],
      "payment" => [ "£1,240.00", "Company bank account" ],
      "consent" => [ "Larkhill Calendar wants access", nil ],
      "human_check" => [ "Tick the box above.", nil ] }.each do |template, (text, field)|
      link = links(:fake_invoice_link)
      link.update!(outcome: template == "human_check" ? "malware" : "bait_landing", **landing(template))
      MissionAttempt.sole.attempt_actions.where(kind: %w[ click_link close_landing submit_credentials run_download share_details ]).delete_all
      visit current_path
      within("#mission_inbox") { click_on "URGENT invoice" }
      within("#mission_reader") { find(".fake-link", text: "Pay now").click }

      within("dialog") do
        assert_text text
        assert_selector "[data-testid=address-bar]", text: "https://larkhill-portal.example.net/login"
        assert_no_selector "input[type=text], input[type=password], textarea"
      end
      assert_accessible
      assert_no_answers

      within("dialog") do
        find("[data-testid=page-field] option", text: "#{field}:").select_option if field
        click_on link.button
        assert_text "that's been submitted"
      end
      assert_no_selector "[role=alert]"
      assert_no_answers
      within("dialog") { click_on "Close tab" }
      assert_no_selector "dialog"
      assert MissionAttempt.sole.scorecard.message_result_for("fake_invoice").compromised?, template
    end
  end

  test "a disguised attachment asks before it runs, and running it just closes it" do
    within("#mission_reader") { click_on "Open attachment Remittance_4471.pdf.exe" }

    within("dialog") do
      assert_text "Open this file?"
      assert_no_answers
      click_on "Open file"
    end
    assert_no_selector "dialog"
    assert_no_selector "[role=alert]"
  end

  private
    def pick_password
      select "Password: #{MissionAttempt.sole.persona.password}", from: "Password"
    end

    # Signs in on the page a message's link opens, returning what the page said before and after,
    # without its host name.
    def sign_in_through(subject, link, host)
      within("#mission_inbox") { click_on subject }
      within("#mission_reader") do
        assert_selector "h2", text: subject
        find(".fake-link", text: link).click
      end

      page_text = -> { find("dialog .overflow-y-auto").text.gsub(host, "HOST").sub(/\A\S\s+HOST/, "HOST") }
      within("dialog") { assert_selector "[data-testid=address-bar]", text: host }
      before = page_text.call
      assert_no_answers
      assert_not_includes page.html, "SECRET TASK"
      within("dialog") do
        pick_password
        click_on "Sign in"
        assert_text "that's been submitted"
      end
      after = page_text.call
      assert_no_selector "[role=alert]"
      assert_no_answers
      within("dialog") { click_on "Close tab" }
      assert_no_selector "dialog"
      [ before, after ]
    end
end
