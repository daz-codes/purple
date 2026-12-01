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
# templates have the same button wherever they appear. Some templates also show text authored for the
# page (#page): the app asking for permissions, or the steps of a human check. It's on the page the
# player opens, so it's a clue they can judge, never an answer.
#
# SECRET: task says what a genuine page is for, when its button can't ("Submit my claim", on a sign-in
# page). Only genuine pages have one, so it must never reach the browser before the debrief.
class Link < ApplicationRecord
  # Templates with a button to press, by the move that presses it. These are the only ones where an
  # outcome other than harmless can happen.
  SUBMIT_TEMPLATES = %w[ portal payment consent ].freeze
  SIGN_IN_TEMPLATES = %w[ sign_in viewer popup ].freeze
  RUN_TEMPLATES = %w[ download human_check ].freeze
  ACTION_TEMPLATES = (SUBMIT_TEMPLATES + SIGN_IN_TEMPLATES + RUN_TEMPLATES).freeze
  LANDING_TEMPLATES = (ACTION_TEMPLATES + %w[ article document ]).freeze

  # The detail a template always asks for, and won't go on without. Its form can ask for more.
  REQUIRED_DETAILS = SIGN_IN_TEMPLATES.index_with("password").merge("payment" => "bank_account").freeze
  # Templates that can ask for details, in fields filled by picking chips.
  FORM_TEMPLATES = ([ "portal" ] + REQUIRED_DETAILS.keys).freeze

  BUTTONS = {
    "sign_in" => "Sign in", "viewer" => "View document", "popup" => "Sign in", "payment" => "Pay now",
    "consent" => "Allow", "download" => "Open file", "human_check" => "Continue"
  }.freeze

  # The text each template needs authored for it. Lists are lists of text; everything else is text.
  PAGE_FIELDS = {
    "viewer" => %w[ document shared_by ], "popup" => %w[ address ], "payment" => %w[ payee amount ],
    "consent" => %w[ app permissions ], "human_check" => %w[ steps ]
  }.freeze
  PAGE_LISTS = %w[ permissions steps ].freeze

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
  validates :task, absence: true, unless: :task_allowed?
  validate :page_has_its_fields

  # Whether its address has letters from another alphabet, so its real host is in Punycode.
  def lookalike?
    URI(actual_url).host.to_s.split(".").any? { |label| label.start_with?("xn--") }
  end

  def trap?
    outcome_bait_landing? || outcome_malware?
  end

  # Whether its page has a button to press.
  def action_page?
    landing_template.in?(ACTION_TEMPLATES)
  end

  # Whether its page has somewhere to put the details its message asks for.
  def form?
    landing_template.in?(FORM_TEMPLATES)
  end

  # The key of the detail its page always asks for, if there is one.
  def required_detail
    REQUIRED_DETAILS[landing_template]
  end

  # Whether it needs a task: a genuine page whose button doesn't say what it's for.
  def task_allowed?
    outcome_portal? && !portal_page?
  end

  # What a genuine page is for, as a task: "Submit my claim for £86.40".
  def purpose
    task.presence || button
  end

  # The label on its page's button, if it has one.
  def button
    portal_action || BUTTONS[landing_template]
  end

  private
    def portal_page?
      landing_template == "portal"
    end

    def page_has_its_fields
      expected = PAGE_FIELDS.fetch(landing_template, [])
      return if page.keys.sort == expected.sort && page.values.all?(&:present?)

      errors.add(:page, expected.any? ? "needs #{expected.to_sentence}, and nothing else" : "must be empty")
    end
end
