# A link inside a message. The browser only ever sees its key and URLs.
#
# Two independent things decide what happens when it's clicked. Its landing_template is what the page
# looks like, and nothing more: any template can be genuine or malicious. Its outcome is what the page
# does, and stays on the server:
# - portal: the page where the player does what a genuine message asks
# - harmless: nothing to do, and nothing to fall for
# - bait_landing, malware: a trap, sprung by pressing the page's button
#
# A portal page's button is labelled by its portal_action ("Confirm the delivery slot"). The other
# templates have the same button wherever they appear.
class Link < ApplicationRecord
  LANDING_TEMPLATES = %w[ portal sign_in download article document ].freeze
  # Templates with a button to press, so the only ones where an outcome other than harmless can happen.
  ACTION_TEMPLATES = %w[ portal sign_in download ].freeze
  # Templates that can ask for details, in fields filled by picking chips.
  FORM_TEMPLATES = %w[ portal sign_in ].freeze
  BUTTONS = { "sign_in" => "Sign in", "download" => "Open file" }.freeze

  enum :outcome, { portal: "portal", harmless: "harmless", bait_landing: "bait_landing", malware: "malware" },
    prefix: true, validate: true

  belongs_to :message

  validates :key, presence: true, uniqueness: { scope: :message_id }
  validates :display_url, :actual_url, presence: true
  validates :landing_template, inclusion: { in: LANDING_TEMPLATES }
  validates :landing_template, inclusion: { in: ACTION_TEMPLATES, message: "needs a button, as the outcome isn't harmless" },
    unless: :outcome_harmless?
  validates :landing_template, exclusion: { in: ACTION_TEMPLATES, message: "has a button, so the outcome can't be harmless" },
    if: :outcome_harmless?
  validates :portal_action, presence: true, if: :portal_page?
  validates :portal_action, absence: true, unless: :portal_page?

  def trap?
    outcome_bait_landing? || outcome_malware?
  end

  # Whether its page has somewhere to put the details its message asks for.
  def form?
    landing_template.in?(FORM_TEMPLATES)
  end

  def sign_in_page?
    landing_template == "sign_in"
  end

  # The label on its page's button, if it has one.
  def button
    portal_action || BUTTONS[landing_template]
  end

  private
    def portal_page?
      landing_template == "portal"
    end
end
