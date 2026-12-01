# Plays Blue against the campaign's own email: "Your attack, from the other side".
class RedCampaigns::PracticeRoundsController < ApplicationController
  include RedCampaignScoped

  rate_limit to: 20, within: 1.minute,
    with: -> { redirect_to targets_path, alert: "You're starting practice rounds too quickly. Try again in a minute." }
  rescue_from RedCampaign::Rejected, with: ->(rejection) { redirect_to @campaign, alert: rejection.message }

  def create
    redirect_to @campaign.practise
  end
end
