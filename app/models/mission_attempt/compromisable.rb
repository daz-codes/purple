# The moves on sign-in pages and downloads, and the kinds of action that mean the player fell for it:
# giving a trap what it asked for, or running its file. The page's outcome decides which kind is
# recorded (see MissionAttempt::Tab#press_kind), so signing in to a genuine page, or opening a genuine
# file, is never a compromise.
#
# Nothing in the mission says which it was: a sign-in page carries on to a plain confirmation, as real
# phishing kits do, and an opened file simply closes. The damage is revealed in the debrief.
#
# Mock sign-in pages never collect anything: the form's fields have no names, so nothing typed is
# ever sent. The server only records that the button was pressed.
module MissionAttempt::Compromisable
  extend ActiveSupport::Concern

  COMPROMISING_KINDS = %w[ submit_credentials run_download ].freeze

  # details: chips picked for any other fields the page asks for (a memorable word, a staff number).
  def submit_credentials(details: [])
    press_button "sign_in", "There's no sign-in page open.", details:
  end

  def run_download
    press_button "download", "There's no download open."
  end
end
