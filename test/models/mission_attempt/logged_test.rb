require "test_helper"

class MissionAttempt::LoggedTest < ActiveSupport::TestCase
  setup do
    @attempt = MissionAttempt.start(user: users(:one), mission: missions(:month_end))
  end

  test "every move is logged with what it was done to" do
    missions(:month_end).update!(difficulty: "advanced")
    @attempt.reload
    @attempt.expand_headers(messages(:real_invoice))
    @attempt.verify_sender(messages(:real_invoice))

    assert_equal [ [ "expand_headers", "real_invoice", 0 ], [ "verify_sender", "real_invoice", 30 ] ],
      @attempt.attempt_actions.reload.map { |action| [ action.kind, action.target_key, action.penalty_seconds ] }
  end

  test "the log is append-only" do
    action = @attempt.read(messages(:real_invoice))

    assert_raises(ActiveRecord::ReadOnlyRecord) { action.update!(at_seconds: 5) }
  end

  test "a rejected move logs nothing" do
    assert_raises(MissionAttempt::Rejected) { @attempt.read(messages(:fake_invoice)) }

    assert_empty @attempt.attempt_actions.reload
  end
end
