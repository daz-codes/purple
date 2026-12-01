module MissionsHelper
  KIND_LABELS = { "inbox" => "Inbox", "messages" => "Messages", "signals" => "Signals" }.freeze

  def mission_kind_label(mission)
    KIND_LABELS.fetch(mission.kind)
  end

  # What a check costs on a mission. It's the same for every message, so it says nothing about any of them.
  def check_cost_notice(mission, relaxed:)
    seconds = MissionAttempt::Timed::CHECK_PENALTIES.fetch(mission.difficulty)
    if relaxed
      "You're in relaxed mode, so checking never affects your score."
    elsif seconds.zero?
      "Checking costs no time."
    else
      "Each check adds #{seconds} seconds to your time. Going back to a bookmark for the same message is free."
    end
  end
end
