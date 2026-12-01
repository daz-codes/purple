# A practice round: a short mission with the email a player built in the Workshop among genuine ones
# (see RedCampaign::PracticeInbox). It's played and debriefed like any other mission, but it's only
# practice: it's never scored, and earns no XP, streak, badge or unlock.
#
# User#mission_attempts leaves practice rounds out, so nothing that counts attempts has to remember to.
# They belong to their campaign instead (RedCampaign#practice_rounds). The database won't let one be scored.
module MissionAttempt::Practisable
  extend ActiveSupport::Concern

  included do
    belongs_to :red_campaign, optional: true
  end

  def practice?
    red_campaign_id.present?
  end

  # A practice round is played from its own stored copy, so it never depends on the mission's messages,
  # and changes to them can't change it.
  def mission
    return super unless practice? && practice_content.present?

    @practice_mission ||= MissionAttempt::ContentSnapshot.new(practice_content).mission
  end

  # The move that would have stopped the player's email.
  def stopping_move
    practice_content["stopping_move"]
  end
end
