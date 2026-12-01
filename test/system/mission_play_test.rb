require "application_system_test_case"

# Plays the fixture month-end mission to the end. At the start: the real invoice (needs approving on its
# portal) and a newsletter. The fake invoice arrives once one message is dealt with; the supplier's
# thank-you once the real invoice is.
class MissionPlayTest < ApplicationSystemTestCase
  setup do
    missions(:month_end).update!(difficulty: "advanced") # so checking takes time
  end

  test "check a message each way: its own contact details, the directory, and the real site from a bookmark" do
    sign_in users(:one)
    visit mission_path(missions(:month_end))
    click_on "Start mission"
    within("#mission_inbox") { click_on "Invoice ready" }
    within("#mission_reader") { assert_selector "h2", text: "Invoice ready" }
    find("summary", text: "Check this").click
    assert_text "Each check adds 30 seconds to your time."
    assert_accessible
    assert_no_answers

    click_on "Use the contact details in this message"
    assert_selector "[data-testid=call-back-result]", text: /#{Regexp.union(MissionAttempt::Verifiable::REASSURANCES)}/

    find("summary", text: "Check this").click
    click_on "Call someone from the directory"
    assert_selector "[data-testid=verify-result]", text: "Tidemark confirm they sent it."

    find("summary", text: "Check this").click
    click_on "⭐ Supplier portal"
    within("dialog") do
      assert_selector "[data-testid=address-bar]", text: "https://portal.larkhill.example/"
      assert_selector "[data-testid=waiting]", text: "Invoice 4471, to approve"
      assert_no_text "A note from Tidemark"
    end
    assert_accessible
    assert_no_answers

    # The bookmarks are in the browser too.
    within("dialog") do
      click_on "⭐ HR portal"
      assert_selector "[data-testid=address-bar]", text: "https://hr.larkhill.example/"
      assert_text "Nothing's waiting for you here."
    end
    assert_no_answers
    within("dialog") { click_on "Close tab" }
    assert_no_selector "dialog"

    within("#mission_reader") do
      find(".fake-link", text: "Review").click
    end
    within("dialog") do
      click_on "Approve invoice"
      assert_text "that's been submitted"
      click_on "Close tab"
    end
    accept_confirm { click_on "Stand down" }

    assert_selector "[data-testid=debrief-checks]", text: "You checked through a trusted channel before acting."
    assert_selector "[data-testid=debrief-checks]", text: "You went to the Supplier portal yourself"
    assert_selector "[data-testid=debrief-checks]", text: "it told you nothing"
    assert_equal 4 * 30, MissionAttempt.sole.penalty_seconds
    assert_accessible
  end

  test "deal with every message: approve the invoice, archive what needs nothing, report the phish" do
    sign_in users(:one)
    visit mission_path(missions(:month_end))
    assert_text "It's month-end."
    click_on "Start mission"

    # No task list, no clock, no meters: just the inbox.
    assert_selector "[data-testid=inbox-count]", text: "2 emails to deal with"
    assert_no_selector "[data-testid=clock]"
    assert_no_text "Productivity"

    # The player's own details for this attempt, and who they can check with.
    attempt = users(:one).mission_attempts.open.sole
    within("[data-testid=persona-card]") do
      assert_text "Robin Ashby"
      assert_selector "[data-testid=persona-staff-number]", text: attempt.persona.staff_number
      assert_selector "[data-testid=persona-memorable-word]", text: attempt.persona.memorable_word
    end
    within("[data-testid=staff-directory]") { assert_text "Ext 4400, or the IT portal" }
    within("#mission_inbox") { assert_text "Invoice ready" }
    assert_no_text "URGENT invoice"
    assert_no_answers

    # The newsletter needs nothing: archive it. That brings the next message.
    within("#mission_inbox") { click_on "This week at Larkhill" }
    within("#mission_reader") do
      assert_selector "h2", text: "This week at Larkhill"
      click_on "Archive"
    end
    assert_text "1 new message arrived."
    within("#mission_inbox") { assert_text "URGENT invoice" }
    within("#mission_inbox") { assert_text "Done (1)" }

    # The real invoice: approve it on its portal, then archive it.
    within("#mission_inbox") { click_on "Invoice ready" }
    within("#mission_reader") do
      assert_selector "h2", text: "Invoice ready"
      find(".fake-link", text: "Review").hover
      assert_text "https://portal.larkhill.example/invoices/4471"
      find(".fake-link", text: "Review").click
    end
    within("dialog") do
      assert_selector "[data-testid=address-bar]", text: "https://portal.larkhill.example/invoices/4471"
      click_on "Approve invoice"
      assert_text "that's been submitted"
      click_on "Close tab"
    end
    within("#mission_reader") { click_on "Archive" }
    within("#mission_inbox") { assert_text "Thanks for approving" }
    assert_no_answers

    # The phish: check it, then report it.
    within("#mission_inbox") { click_on "URGENT invoice" }
    within("#mission_reader") do
      assert_selector "h2", text: "URGENT invoice"
      assert_no_text "accounts@tidemark-billing.example"
      click_on "Show full headers"
      assert_text "accounts@tidemark-billing.example"
      assert_text "nw.payments@freemail.test"
      find("summary", text: "Check this").click
      click_on "Call someone from the directory"
      assert_selector "[data-testid=verify-result]", text: "Tidemark haven't changed their bank details."
      click_on "Report phishing"
    end
    within("#mission_inbox") { assert_text "Reported (1)" }
    assert_no_answers

    # The last message: archiving it clears the inbox, and the mission ends by itself.
    within("#mission_inbox") { click_on "Thanks for approving" }
    within("#mission_reader") do
      assert_selector "h2", text: "Thanks for approving"
      click_on "Archive"
    end

    assert_selector "h1", text: "Month-end"
    assert_selector "[data-testid=debrief-ending]", text: /You cleared your inbox in .+\. The target was 10 minutes\./
    assert_selector "[data-testid=debrief-headline]",
      text: "You reported 1 of 1 phish, dealt with 3 of 3 genuine messages, and spotted 0 of 2 red flags."

    # The call was instant on screen, but cost 30 seconds of the mission's time.
    find("summary", text: "Your mission, move by move").click
    assert_selector "[data-testid=debrief-timeline]", text: "Checked “URGENT invoice” using contact details you already had (+30 s)"
    assert_operator MissionAttempt.sole.elapsed_seconds, :>=, 30
  end
end
