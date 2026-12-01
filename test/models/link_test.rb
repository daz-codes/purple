require "test_helper"

class LinkTest < ActiveSupport::TestCase
  test "a portal link needs a button to press, and only portal links may have one" do
    portal = links(:real_invoice_link)
    portal.portal_action = nil
    assert_not portal.valid?

    bait = links(:fake_invoice_link)
    bait.portal_action = "Sign in"
    assert_not bait.valid?

    bait.landing_template = "portal"
    assert bait.valid?, "a trap can look like a portal"
  end

  test "any template with a button can be genuine or a trap" do
    %w[ portal bait_landing malware ].product(Link::ACTION_TEMPLATES).each do |outcome, landing_template|
      link = links(:fake_invoice_link)
      link.assign_attributes(outcome:, **landing(landing_template))
      assert link.save, "#{outcome} on #{landing_template}: #{link.errors.full_messages.to_sentence}"
      assert_equal outcome != "portal", link.trap?
      assert link.button.present?
    end
  end

  test "a page has exactly the text its template shows" do
    link = links(:fake_invoice_link)
    link.assign_attributes(landing("payment"))
    assert link.valid?

    [ {}, { "payee" => "Tidemark" }, link.page.merge("legit" => "no"), link.page.merge("amount" => "") ].each do |page|
      link.page = page
      assert_not link.valid?, page.inspect
    end

    link.assign_attributes(landing("sign_in").merge(page: { "payee" => "Tidemark" }))
    assert_not link.valid?
  end

  test "a page has a button exactly when its outcome isn't harmless, and the database enforces it" do
    link = links(:fake_invoice_link)
    link.landing_template = "article"
    assert_not link.valid?
    link.outcome = "harmless"
    assert link.valid?
    link.landing_template = "sign_in"
    assert_not link.valid?

    assert_raises(ActiveRecord::StatementInvalid) { links(:fake_invoice_link).reload.update_column(:outcome, "harmless") }
  end

  test "the database enforces the portal rule too" do
    assert_raises(ActiveRecord::StatementInvalid) { links(:fake_invoice_link).update_column(:portal_action, "Sign in") }
  end

  test "rejects unknown landing templates" do
    link = links(:fake_invoice_link)
    link.landing_template = "real_bank_login"
    assert_not link.valid?
  end
end
