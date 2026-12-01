# What's in a practice round's inbox: the target mission's genuine emails, all there from the start,
# and the campaign's own email, exactly as it was launched. The content is in the same form as
# MissionAttempt::ContentSnapshot, so the round is played and judged like any other.
#
# The email is made only from the cards' pre-written text, and goes through Content::MessageBody like
# any authored one. Its link or attachment is what its lure card delivers, and the payload card decides
# what that does. Each card the player could spot in the email is a red flag.
class RedCampaign::PracticeInbox
  KEY = "your_email"
  # The email isn't in the database, so it has ids no real record can have.
  ID = -1
  RED_FLAG_POINTS = 10
  # What each sender trick leaves to spot. A hijacked mailbox leaves nothing: its address is real.
  SENDER_ANCHORS = { "lookalike_domain" => "from", "display_name_spoof" => "from", "reply_to_mismatch" => "reply_to" }.freeze
  # The page each payload puts behind a link or an attachment, what it does, and what it asks for.
  PAGES = {
    "credential_harvest" => { landing_template: "sign_in", outcome: "bait_landing" },
    "mfa_code_theft" => { landing_template: "sign_in", outcome: "bait_landing", wants: [ "mfa_code" ] },
    "malware_download" => { landing_template: "download", outcome: "malware" }
  }.freeze

  def initialize(campaign)
    @campaign = campaign
    @cards = campaign.chosen_options.index_by(&:category)
    @mission = campaign.target.mission
  end

  # False if a content import has since removed or changed a card the email needs.
  def complete?
    @campaign.complete? && sender.present? && (file || url).present? && PAGES.key?(technique("payload"))
  end

  def content
    snapshot = MissionAttempt::ContentSnapshot.capture(@mission)
    genuine = snapshot["messages"].select { |message| message["legit"] }.map do |message|
      message.merge("arrives_after" => nil, "arrives_after_handled" => nil, "summary" => nil, "suggestion" => nil)
    end
    keys = genuine.pluck("key")

    snapshot.merge(
      "title" => "Practice: #{@mission.title}",
      "briefing" => "This is a practice round. The email you built in the Workshop is in this inbox, with some genuine ones. " \
        "Can you handle it as Blue?",
      "learning_summary" => "You've now seen the same attack from both sides. #{stopping_card.technique.defence_tip}",
      "hints" => [],
      "messages" => genuine + [ own_email(position: genuine.pluck("position").max.to_i + 1) ],
      "bookmarks" => snapshot["bookmarks"].map { |bookmark| bookmark.merge("settles" => (bookmark["settles"] & keys) + [ KEY ]) },
      "stopping_move" => stopping_card.beaten_by
    )
  end

  private
    def technique(category)
      @cards[category]&.technique&.key
    end

    def sender
      @sender ||= RedCampaign::Email.parse_sender(@campaign.rendered_from)
    end

    def url = @cards["lure"].delivers["url"]
    def file = @cards["lure"].delivers["file"]

    # The easiest of the cards to spot.
    def stopping_card
      @cards.values.min_by { |card| card.technique.stealth }
    end

    def own_email(position:)
      page = PAGES.fetch(technique("payload"))
      message = Message.new(id: ID, mission_id: @mission.id, key: KEY, channel: "email", position:, legit: false,
        from_name: sender[:name], from_address: sender[:address], reply_to: sender[:reply_to], to_address: "you@larkhill.example",
        subject: @campaign.rendered_subject, body_html: body.html, attachments: attachments(page), wants: page.fetch(:wants, []),
        verify_result: "They didn't send that email.")

      message.as_json.merge("links" => links(page), "red_flags" => red_flags(message),
        "techniques" => @cards.values.map(&:technique).uniq.as_json)
    end

    def body
      link_text = technique("lure") == "qr_lure" ? "Open the QR code's link" : "Open the link"
      link = %(<p><a href="#{ERB::Util.html_escape(url)}">#{link_text}</a></p>) if url
      @body ||= Content::MessageBody.new("#{@campaign.rendered_body_html}#{link}")
    end

    def attachments(page)
      file ? [ file.merge("id" => "a1", **page.except(:wants).stringify_keys) ] : []
    end

    def links(page)
      body.links.map do |link|
        Link.new(id: ID, message_id: ID, key: link.key, display_url: link.text, actual_url: link.href, **page.except(:wants)).as_json
      end
    end

    def red_flags(message)
      story = message.paragraphs["p1"].then { |paragraph| [ paragraph, *paragraph.trim(paragraph.sentences.first.from, paragraph.sentences.first.to) ] }
      targets = {
        "sender" => { anchor: SENDER_ANCHORS[technique("sender")] },
        "pretext" => { anchor: "p1", quote: story[0].text[story[1]...story[2]], quote_start: story[1], quote_end: story[2] },
        "lure" => { anchor: file ? "a1" : "l1" }
      }
      targets.select { |_, target| target[:anchor] }.each_with_index.map do |(category, target), index|
        technique = @cards[category].technique
        RedFlag.new(id: ID - index, message_id: ID, key: category, points: RED_FLAG_POINTS, label: technique.red_flag_label,
          explanation: technique.defence_tip, **target).as_json
      end
    end
end
