# Doing what a genuine message asks on the page its link opens: confirming the delivery slot or
# approving the invoice on a portal, signing in, or opening an installer. It's recorded as use_portal
# whichever the page looks like (see MissionAttempt::Tab#press_kind).
#
# Submitting a portal, paying, or allowing an app is this module's move; a trap can look like any of them, and
# then it's recorded as falling for it. The page shows the same plain confirmation either way, so
# it never says whether the player was right.
module MissionAttempt::Portals
  extend ActiveSupport::Concern

  # details: chips picked for the page's fields, if it has any (see MissionAttempt::Sharing).
  def use_portal(details: [])
    press_button Link::SUBMIT_TEMPLATES, "There's nothing to do on this page.", details:
  end

  def used_portal?(message)
    done?(:use_portal, message.key)
  end
end
