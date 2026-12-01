# The moves on pages that sign the player in (a sign-in page, a shared document, a pop-up) and pages
# that have them run something (a download, or the steps of a human check), and the kinds of action that mean the player fell for it:
# giving a trap what it asked for, or running its file. The page's outcome decides which kind is
# recorded (see MissionAttempt::Tab#press_kind), so signing in to a genuine page, or opening a genuine
# file or attachment, is never a compromise.
#
# Nothing in the mission says which it was: a sign-in page carries on to a plain confirmation, as real
# phishing kits do, and an opened file simply closes. The damage is revealed in the debrief.
#
# Sign-in pages have no text box: the password is the persona's made-up one, picked as a chip like any
# other detail. Nothing is ever run either: the steps of a human check are only words on a page.
module MissionAttempt::Compromisable
  extend ActiveSupport::Concern

  COMPROMISING_KINDS = %w[ submit_credentials run_download ].freeze

  # details: chips picked for the page's fields: the password, and anything else it asks for.
  def submit_credentials(details: [])
    press_button Link::SIGN_IN_TEMPLATES, "There's no sign-in page open.", details:
  end

  def run_download
    press_button Link::RUN_TEMPLATES, "There's no download open."
  end
end
