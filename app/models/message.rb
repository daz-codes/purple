# An email, SMS or chat message in a mission.
#
# Each message arrives at the start of the mission, once a number of messages have been dealt with
# (arrives_after_handled), or once one particular message has (arrives_after: its key). A genuine
# message expects something: a reply, an action on its portal page, or just archiving, and is worth
# its points when handled that way. urgent_within_minutes, if set, is how soon after it arrives it
# must be handled for full points.
#
# A message that asks a question can say where its answer was: answer_in_key names an earlier message
# in the mission, and answer_in_quote the words in it that answer the question.
#
# A genuine message can need private details (needs: detail keys) and a phish can want them (wants:);
# a message can also hold details the player learns from it (details:, quoted in its text). See
# Mission::Detail.
#
# summary is what the AI assistant says about the message, and suggestion what it suggests doing.
#
# SECRET: summary and suggestion (until the player asks), needs, wants, the details a message holds, legit, expects, points, urgency, links' outcomes, red flags, techniques, attachment outcomes,
# reply outcomes and where an answer was are answers. They must never reach the browser before the
# debrief. So are the arrival triggers: they'd tell the player how many messages are still to come.
class Message < ApplicationRecord
  enum :channel, { email: "email", sms: "sms", chat: "chat" }, validate: true
  enum :expects, { reply: "reply", act: "act", archive: "archive" }, prefix: true, validate: { allow_nil: true }

  belongs_to :mission
  has_many :links, -> { order(:id) }, dependent: :destroy
  has_many :red_flags, -> { order(:id) }, dependent: :destroy
  has_many :message_techniques, dependent: :destroy
  has_many :techniques, through: :message_techniques

  validates :key, presence: true, uniqueness: { scope: :mission_id }
  validates :from_name, :from_address, :body_html, presence: true
  validates :legit, inclusion: { in: [ true, false ] }
  validates :position, numericality: { only_integer: true }
  validates :points, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :expects, presence: true, if: :legit?
  validates :expects, absence: true, unless: :legit?
  validates :suggestion, absence: { message: "needs a summary" }, if: -> { summary.blank? }

  # Whether hidden instructions in it hijack the assistant's summary.
  def hijacks_summary?
    techniques.any? { |technique| technique.key == "prompt_injection" }
  end

  def phish?
    !legit?
  end

  # The earlier message that held the answer to the question this one asks. Debrief only.
  def answer_source
    mission.messages.find { |message| message.key == answer_in_key } if answer_in_key
  end

  def arrives_at_start?
    arrives_after_handled.nil? && arrives_after.nil?
  end

  # The parts of the message a player can flag as a whole, by their neutral ids: the headers, then
  # every link and attachment. Text is flagged by highlighting within a paragraph (see #paragraphs).
  # Everything is flaggable, so this says nothing about which parts are red flags. A text or chat on
  # the phone shows only its sender and body.
  #
  # The importer checks red flags against these too, so the two can't disagree.
  def whole_anchors
    @whole_anchors ||= header_anchors +
      Nokogiri::HTML5.fragment(body_html).css("[data-anchor]").map { |node| node["data-anchor"] }.grep(/\Al\d+\z/) +
      attachments.map { |attachment| attachment["id"] }
  end

  def header_anchors
    return [ "from" ] unless email?

    [ "from", ("to" if to_address.present?), ("reply_to" if reply_to.present?), ("subject" if subject.present?) ].compact
  end

  # The body's text blocks, by anchor (p1, p2…).
  def paragraphs
    @paragraphs ||= Message::Paragraph.all_in(body_html).index_by(&:anchor)
  end

  # Anything that isn't what it looks like: hidden text and disguises (see Message::Trick). SECRET until the debrief: only a phish has any.
  def tricks
    Message::Trick.all_in(self)
  end

  # The body as one line of plain text, for lists of messages: only what the player can see in it.
  def preview
    body = Nokogiri::HTML5.fragment(body_html)
    body.css("span[class]").each { |node| node.remove if node["class"].in?(Message::Trick::STYLES) }
    body.css(Content::MessageBody::BLOCK_TAGS.join(", ")).each { |block| block.add_next_sibling(" ") } # so they don't run together
    body.text.delete(Content::Disguise::ZERO_WIDTH).squish
  end

  # The paragraph a block or sentence anchor (p2, p2s1) belongs to.
  def paragraph_for(anchor)
    paragraphs[anchor.to_s[/\Ap\d+/]]
  end

  def link(key)
    links.find { |link| link.key == key }
  end

  # Header anchors only shown once the player has expanded the full headers.
  EXPANDED_HEADER_ANCHORS = %w[ to reply_to ].freeze

  def attachment(id)
    attachments.find { |attachment| attachment["id"] == id } if id
  end

  # Attachment details that are safe to show. Each attachment's outcome stays on the server.
  def visible_attachments
    attachments.map { |attachment| attachment.slice("id", "name", "type", "size") }
  end

  # The canned replies a text or chat message offers, by their neutral ids (r1, r2…).
  def reply(id)
    replies.find { |reply| reply["id"] == id } if id
  end

  # The private details quoted in this message's text, for the player to save as notes.
  def learned_details
    details.map { |stored| Mission::Detail.learned(key, stored) }
  end

  # The reply that asks why the sender needs the details (outcome ask_why), if it offers one.
  def ask_why_reply
    replies.find { |reply| reply["outcome"] == "ask_why" }
  end

  # The answer sent back when the player shares details. The same for every message unless the author
  # wrote one, so it gives nothing away.
  DEFAULT_SHARE_RESPONSE = "Thanks, got it.".freeze

  def share_response_text
    share_response.presence || DEFAULT_SHARE_RESPONSE
  end

  # Reply options that are safe to show: only their text. What each one leads to stays on the server.
  def visible_replies
    replies.map { |reply| reply.slice("id", "text") }
  end
end
