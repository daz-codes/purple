require "test_helper"

class MissionAttempt::SourcedTest < ActiveSupport::TestCase
  setup do
    missions(:month_end).update!(difficulty: "advanced") # where checks cost the most
    @attempt = MissionAttempt.start(user: users(:one), mission: missions(:month_end))
    @message = messages(:real_invoice)
  end

  test "the source stays open through other moves until it's closed, for that message only, and is free" do
    assert_not @attempt.viewing_raw?(@message)
    @attempt.view_raw(@message)
    @attempt.flag(@message, "from")

    assert @attempt.viewing_raw?(@message)
    assert_not @attempt.viewing_raw?(messages(:newsletter))
    assert_raises(MissionAttempt::Rejected, match: /already looking/) { @attempt.view_raw(@message) }

    @attempt.close_raw(@message)
    assert_not @attempt.viewing_raw?(@message)
    assert_raises(MissionAttempt::Rejected, match: /aren't looking/) { @attempt.close_raw(@message) }

    @attempt.view_raw(@message)
    assert @attempt.viewing_raw?(@message)
    assert_equal 0, @attempt.reload.penalty_seconds
  end

  test "only a message still in the inbox" do
    assert_raises(MissionAttempt::Rejected, match: /isn't in your inbox/) { @attempt.view_raw(messages(:fake_invoice)) }
    @attempt.archive(messages(:newsletter))
    assert_raises(MissionAttempt::Rejected, match: /already dealt with/) { @attempt.view_raw(messages(:newsletter)) }
  end
end
