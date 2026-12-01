# The page open in the in-game browser: a link the player clicked, or an attachment or bookmark they opened.
# Built from the action that opened it, so it's never stored separately from the log.
#
# #landing picks the page the server renders, and says only what it looks like. Whether it's a trap
# (#trap?) comes from the hidden outcome, so nothing rendered during a mission may depend on that.
class MissionAttempt::Tab
  attr_reader :message, :source

  # source: { "link" => "l1" }, { "attachment" => "a1" } or { "bookmark" => "b3f…" }, as recorded in the action's result.
  # submitted: the page's button (sign in, or the portal's action) has been pressed.
  def initialize(message:, source:, submitted: false)
    @message = message
    @source = source
    @submitted = submitted
  end

  def submitted?
    @submitted
  end

  def link
    return @link if defined?(@link)

    @link = (message.links.find { |link| link.key == source["link"] } if source["link"])
  end

  def attachment
    message.attachment(source["attachment"])
  end

  def bookmark
    message.mission.bookmark(source["bookmark"])
  end

  def landing
    if link
      link.landing_template
    elsif attachment
      # Every authored attachment asks before it opens, whatever it turns out to be. Only the player's own
      # email in a practice round can have one that opens another page (RedCampaign::PracticeInbox).
      attachment.fetch("landing_template", "download")
    elsif bookmark
      "bookmark"
    end
  end

  # False once a content re-import has removed the link or attachment this tab was opened from.
  def showable?
    landing.present?
  end

  # Whether the player can fall for it here. Opening a trap and backing out is a near miss.
  def trap?
    link ? link.trap? : attachment.present? && attachment["outcome"].in?(%w[ malware bait_landing ])
  end

  # What pressing the page's button does, as the kind of action to record. The outcome decides it, not
  # the page: a genuine sign-in or download does what its message asks, just as a portal does.
  def press_kind
    if !trap?
      # Opening a genuine attachment is never what its message asks for, so it's logged but scores nothing.
      attachment ? :open_file : :use_portal
    elsif landing.in?(Link::RUN_TEMPLATES)
      :run_download
    else
      :submit_credentials
    end
  end

  def same_page?(other)
    other.present? && other.message == message && other.source == source
  end

  # What the address bar shows: where the link or bookmark really goes. Attachments open locally, so they
  # have none.
  def address
    link ? link.actual_url : bookmark&.dig("url")
  end

  def host
    URI(address).host if address
  end

  # Whether the address bar shows a padlock. It only means the connection is encrypted: phishing
  # sites have padlocks too.
  def padlock?
    address.to_s.start_with?("https://")
  end

  def title
    attachment&.dig("name") || bookmark&.dig("name") || host
  end

  # The file a download offers: the attachment's name, or the last part of the link's path.
  def file_name
    return attachment["name"] if attachment
    return unless address

    name = File.basename(URI(address).path.to_s)
    name.include?(".") ? name : "document.zip"
  end

  # The details the page asks for, as labelled fields each filled by picking a chip: what a genuine
  # message needs, or what a phish wants. What the page always asks for (the password, or the bank
  # account on a payment page) comes first. Only shown on the page the player chose to open.
  def fields
    return [] unless landing.in?(Link::FORM_TEMPLATES)

    keys = message.phish? ? message.wants : message.needs
    [ Link::REQUIRED_DETAILS[landing], *keys ].compact.uniq.filter_map { |key| message.mission.detail(key) }
  end

  # The detail the page won't go on without, if there is one.
  def required_detail
    key = Link::REQUIRED_DETAILS[landing]
    message.mission.detail(key) if key
  end

  # The text authored for the page (see Link::PAGE_FIELDS).
  def page
    link&.page || {}
  end

  # The label on the page's button, if it has one.
  def button
    link ? link.button : Link::BUTTONS[landing]
  end
end
