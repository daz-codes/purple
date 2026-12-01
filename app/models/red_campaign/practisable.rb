# "Your attack, from the other side": a practice round as Blue against this campaign's own email.
#
# Its other emails are the genuine ones from the target's mission, and its debrief says so. So it only
# opens once the player has finished that mission: otherwise it would give away answers to the
# attempt that's scored.
module RedCampaign::Practisable
  extend ActiveSupport::Concern

  included do
    has_many :practice_rounds, class_name: "MissionAttempt", dependent: :destroy
  end

  def practice_open?
    user.mission_attempts.exists?(mission: target.mission, status: User::Unlocks::ENDED_BY_PLAYER)
  end

  # Starts a practice round, or resumes the one in progress.
  def practise
    reject "Launch your campaign first." unless launched?
    reject "Finish #{target.mission.title} first: this round uses its genuine emails." unless practice_open?

    practice_rounds.open.each(&:expire_if_stale)
    practice_rounds.open.first || start_practice_round
  rescue ActiveRecord::RecordNotUnique
    practice_rounds.open.sole
  end

  private
    def start_practice_round
      inbox = RedCampaign::PracticeInbox.new(self)
      reject "This target's cards have changed since you launched, so this email can't be practised against." unless inbox.complete?

      # In a transaction of its own, so losing a race to start one leaves any outer transaction usable.
      transaction(requires_new: true) do
        practice_rounds.create!(user:, mission: target.mission, relaxed: user.relaxed_mode, practice_content: inbox.content)
      end
    end
end
