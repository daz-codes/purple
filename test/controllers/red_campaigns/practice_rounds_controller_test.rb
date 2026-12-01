require "test_helper"

class RedCampaigns::PracticeRoundsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @campaign = RedCampaign.start(user: users(:one), target: targets(:month_end_target))
    %i[ bank_change spoof link sign_in friday ].each { |key| @campaign.choose(target_options(key)) }
    @campaign.launch
    sign_in_as users(:one)
  end

  test "it says what to finish first, until the mission's been finished" do
    get red_campaign_path(@campaign)
    assert_select "[data-testid=practice]", text: /Finish Month-end/
    post red_campaign_practice_rounds_path(@campaign)
    assert_redirected_to @campaign
    assert_match(/Finish Month-end first/, flash[:alert])

    MissionAttempt.start(user: users(:one), mission: missions(:month_end)).stand_down
    post red_campaign_practice_rounds_path(@campaign)
    assert_redirected_to mission_attempt_path(MissionAttempt.find_by!(red_campaign: @campaign))
  end

  test "only the campaign's owner can start a round, or see one" do
    MissionAttempt.start(user: users(:one), mission: missions(:month_end)).stand_down
    round = @campaign.practise
    sign_out
    sign_in_as users(:two)

    post red_campaign_practice_rounds_path(@campaign)
    assert_response :not_found
    get mission_attempt_path(round)
    assert_response :not_found
  end
end
