require "test_helper"

class RedCampaign::PracticeInboxTest < ActiveSupport::TestCase
  # What each payload card does, by link or by attachment: the page, what pressing its button does, and
  # what it asks for.
  PAYLOADS = {
    "credential_harvest" => [ "sign_in", :submit_credentials, %w[ password ] ],
    "mfa_code_theft" => [ "sign_in", :submit_credentials, %w[ password mfa_code ] ],
    "malware_download" => [ "download", :run_download, [] ]
  }.freeze

  test "it's the mission's genuine emails, all there from the start, and the email that was launched" do
    campaign = build(targets(:month_end_target), target_options(:bank_change, :spoof, :link, :sign_in, :friday))
    mission = MissionAttempt::ContentSnapshot.new(RedCampaign::PracticeInbox.new(campaign).content).mission
    email = mission.messages.last

    assert_equal %w[ newsletter real_invoice supplier_thanks your_email ], mission.messages.map(&:key).sort
    assert mission.messages.all?(&:arrives_at_start?)
    assert_equal [ email ], mission.messages.select(&:phish?)
    assert_equal [ "Tidemark Supply", "tidemark@freemail.test", "New bank details" ], [ email.from_name, email.from_address, email.subject ]
    assert_equal [ "https://portal.tidemark-billing.example/4471", "sign_in", "bait_landing" ],
      email.links.sole.then { |link| [ link.actual_url, link.landing_template, link.outcome ] }
    assert_equal %w[ from p1 l1 ], email.red_flags.map(&:anchor)
    assert_equal "Our bank details have changed.", email.red_flags.second.quote
    assert_equal [ %w[ real_invoice your_email ], %w[ your_email ] ], mission.bookmarks.map { |bookmark| bookmark["settles"] }
    assert_equal "Checking the spoof", RedCampaign::PracticeInbox.new(campaign).content["stopping_move"]
  end

  test "every set of shipped cards makes a fair, playable email" do
    Content::Import.new.run
    Target.published.includes(options: :technique).each do |target|
      slots = TargetOption::CATEGORIES.map { |category| target.options_for(category) }
      slots.first.product(*slots.drop(1)).each do |cards|
        about = "#{target.slug}: #{cards.map(&:key).join(", ")}"
        inbox = RedCampaign::PracticeInbox.new(build(target, cards))
        assert inbox.complete?, about

        mission = MissionAttempt::ContentSnapshot.new(inbox.content.as_json).mission
        email = mission.messages.find(&:phish?)
        sources = email.links.map { |link| { "link" => link.key } } + email.attachments.map { |attachment| { "attachment" => attachment["id"] } }
        tab = MissionAttempt::Tab.new(message: email, source: sources.sole)
        assert tab.trap? && tab.button.present?, about
        assert_equal PAYLOADS.fetch(cards.fourth.technique.key), [ tab.landing, tab.press_kind, tab.fields.map(&:key) ], about
        assert_predicate email.links.each { |link| link.validate }.flat_map { |link| link.errors.full_messages.grep_v(/Key|Message/) }, :empty?, about

        flags = email.red_flags
        assert_includes 2..3, flags.size, about
        assert_equal flags.any? { |flag| flag.anchor == "from" }, cards.second.technique.key.in?(%w[ lookalike_domain display_name_spoof ]), about
        flags.each do |flag|
          next assert_includes(email.whole_anchors, flag.anchor, about) unless flag.quote?

          assert_equal flag.quote, email.paragraphs[flag.anchor].text[flag.quote_start...flag.quote_end], about
        end
        assert_empty Content::ReservedNames.unreserved_names_in([ email.subject, email.preview, email.from_address ].join(" ")), about
        assert Mission::LazyPlay.new(mission).careful.perfect?, "#{about}: careful play is perfect"
        assert inbox.content["stopping_move"].present?, about
      end
    end
  end

  private
    # A launched campaign with these cards, without saving it.
    def build(target, cards)
      email = RedCampaign::Email.new(cards)
      RedCampaign.new(user: users(:one), target:, chosen_option_ids: cards.map(&:id), status: "launched", rendered_from: email.from,
        rendered_subject: email.subject, rendered_body_html: email.body_html)
    end
end
