require "test_helper"

class MissionsHelperTest < ActionView::TestCase
  test "what a check costs depends on the difficulty, and is never a cost in relaxed mode" do
    mission = missions(:month_end)

    mission.difficulty = "beginner"
    assert_equal "Checking costs no time.", check_cost_notice(mission, relaxed: false)
    { "intermediate" => 15, "advanced" => 30 }.each do |difficulty, seconds|
      mission.difficulty = difficulty
      assert_match "Each check adds #{seconds} seconds to your time.", check_cost_notice(mission, relaxed: false)
      assert_equal "You're in relaxed mode, so checking never affects your score.", check_cost_notice(mission, relaxed: true)
    end
  end
end
