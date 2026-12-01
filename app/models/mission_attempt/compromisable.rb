# The moves on sign-in pages and downloads, and the kinds of action that mean the player fell for it:
# giving a trap what it asked for, or running its file. The page's outcome decides which kind is
# recorded (see MissionAttempt::Tab#press_kind), so signing in to a genuine page, or opening a genuine
# file or attachment, is never a compromise.
#
# Nothing in the mission says which it was: a sign-in page carries on to a plain confirmation, as real
# phishing kits do, and an opened file simply closes. The damage is revealed in the debrief.
#
# Sign-in pages have no text box: the password is the persona's made-up one, picked as a chip like any
# other detail. Every sign-in page insists on it, genuine or not, so trying the wrong thing first
# says nothing about the page.
module MissionAttempt::Compromisable
  extend ActiveSupport::Concern

  COMPROMISING_KINDS = %w[ submit_credentials run_download ].freeze

  # details: chips picked for the page's fields: the password, and anything else it asks for.
  def submit_credentials(details: [])
    press_button "sign_in", "There's no sign-in page open.", details:
  end

  def run_download
    press_button "download", "There's no download open."
  end
end
