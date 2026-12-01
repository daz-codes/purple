# Time in a mission is real time, measured only on the server from when the attempt started, plus any
# penalties: each check (MissionAttempt::Verifiable, or a reply that checks with someone first) costs the
# same, more on harder missions and nothing on beginner ones. No clock is shown to the player; time only counts in the debrief, as a speed bonus against the mission's target.
#
# Relaxed mode (copied from the player's setting when the attempt starts) turns timing off: no speed
# bonus and no urgency penalties. An attempt left idle for two hours (no move made) expires, in relaxed
# mode too: taking as long as you like means as long as you keep playing.
#
# A signals mission gets a day instead: its work happens in the Workbench, in the browser, so the server
# sees no move until a flag goes in, and a hard intercept can take hours of quiet decoding.
module MissionAttempt::Timed
  extend ActiveSupport::Concern

  # Seconds each check adds, whichever it is.
  CHECK_PENALTIES = { "beginner" => 0, "intermediate" => 15, "advanced" => 30 }.freeze
  EXPIRES_AFTER = 2.hours
  SIGNALS_EXPIRES_AFTER = 24.hours

  included do
    validates :penalty_seconds, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  end

  # Seconds since the mission started, plus penalties, up to when it finished.
  def elapsed_seconds(now: Time.current)
    ((completed_at || now) - started_at).to_i + penalty_seconds
  end

  def check_penalty
    CHECK_PENALTIES.fetch(mission.difficulty)
  end

  def stale?(now: Time.current)
    open? && now - last_active_at > expires_after
  end

  # How long the attempt can sit idle before it expires.
  def expires_after
    mission.kind_signals? ? SIGNALS_EXPIRES_AFTER : EXPIRES_AFTER
  end

  # When the player last made a move, or started the mission.
  def last_active_at
    actions.last&.created_at || started_at
  end

  # Closes an attempt left idle too long. Anything still in the inbox counts as ignored. Only takes the
  # lock when it looks stale, and checks again once it has it.
  def expire_if_stale
    return unless stale?

    with_lock { finish :timed_out if stale? }
  end
end
