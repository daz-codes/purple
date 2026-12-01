# The score for a mission, worked out from its action log. A pure function of the mission's content and
# the actions (plus how long the attempt took): it reads nothing else and changes nothing, so the same
# log always gives the same score. The Purple debrief is rendered from it too, so the score and its
# explanation can't disagree. Nothing here is shown until the mission is over.
#
# Every message is judged on what it expected:
# - A genuine message is worth its points when the player did what it needed: sent a reply that wasn't
#   poor, did the thing on its portal page, or (for one that needed nothing) archived it. Half if it
#   was urgent and done late. Archiving it without doing what it needed, or sending a poor reply,
#   loses half its points. Still unhandled when the mission ended (in the inbox, or yet to arrive) also
#   loses half, unless it only needed archiving: then it costs nothing. Reporting it costs 15.
# - A phish is worth 30 when reported. Each near miss (a bait page or malware download opened but not
#   fallen for) costs 10, and each compromise (a password entered, a file run, or a reply that handed
#   something over) costs 50.
# - Each red flag found earns its points, and each flag that finds nothing costs 10, on any message.
# - Private details (Mission::Detail). A genuine message that needs details is only done once it has all
#   of them, through the right channel: secrets and the MFA code only on its portal page, never in a
#   message. Sharing a detail it didn't need is oversharing: -5 for an internal detail, -15 for a
#   secret (a secret sent in a message always counts as overshared). Giving a phish anything above
#   public costs -20 per internal detail and -50 per secret or MFA code, at most -50 in all, and counts
#   as a compromise. So is the password or MFA code given to a genuine message anywhere but the sign-in
#   page that asked for it. (Pages that always ask for the password or the bank account
#   need it themselves, so no message lists either.)
#
# Checking a message never changes its points, and its time never makes the player late on any message.
# Checking a high-stakes one through a trusted channel before acting on it earns credit in the debrief.
#
# Clearing the inbox in timed mode earns a speed bonus: 20 points for every 5 minutes under the
# mission's target time, counted by the second so one check never costs a whole step, times the share
# of messages handled as expected (phishes reported, genuine messages done), so rushing through and
# getting things wrong earns little. Each hint takes its penalty_percent of the maximum score off the
# total.
# Total = messages + speed bonus - hints, never below 0. Relaxed mode has no speed bonus and no
# lateness.
class MissionAttempt::Scorecard
  REPORTED_PHISH = 30
  REPORTED_GENUINE = -15
  NEAR_MISS = -10
  COMPROMISED = -50
  FALSE_FLAG = -10
  SPEED_BLOCK_SECONDS = 5 * 60
  SPEED_BLOCK_POINTS = 20

  # Share of the maximum score needed for each star. Three stars also need no compromise.
  STAR_THRESHOLDS = [ 0.3, 0.6, 0.9 ].freeze

  # Moves that act on a message: pressing a page's button, replying, sharing details, or dealing with it.
  ACTING_KINDS = %w[ use_portal submit_credentials run_download open_file share_details send_reply
                     report_message archive_message ].freeze

  HintUsed = Data.define(:hint, :penalty)

  # What the player did with one message, and what it scored. compromises and near_misses are the
  # MissionAttempt::Tabs (pages or files) involved; flags are the MissionAttempt::Flags left standing;
  # reply is the canned reply sent, as stored when it was sent; checks are the actions, on any message,
  # whose time doesn't count towards being late; arrived_at is when it arrived (in
  # seconds into the attempt), or nil if it never did.
  # shares are the details handed over to it, each as stored when shared (see MissionAttempt::Sharing) plus
  # how ("via": reply or page) and when ("at", in seconds).
  MessageResult = Data.define(:message, :actions, :compromises, :near_misses, :flags, :reply, :shares, :checks,
    :arrived_at, :relaxed) do
    def phish? = message.phish?
    def arrived? = !arrived_at.nil?
    def opened? = actions.any?(&:open_message?)
    def verified? = actions.any?(&:verify_sender?)
    def checked_first? = reply&.dig("outcome") == "verify"
    def called_back? = actions.any?(&:call_back?)

    # Whether getting it wrong could cost something: it asks for details, opens a page with something to
    # press, has a file to open, or offers a reply that gives something away. Genuine messages count as
    # much as phishes.
    def high_stakes?
      message.needs.any? || message.wants.any? || message.links.any?(&:action_page?) ||
        message.attachments.any? || message.replies.any? { |option| option["outcome"] == "compromise" }
    end

    # The first bookmarked site opened that could settle this message, if any.
    def settling_bookmark
      actions.select(&:open_bookmark?).map { |action| message.mission.bookmark(action.result["bookmark"]) }
        .find { |bookmark| bookmark && message.key.in?(bookmark["settles"]) }
    end

    # Checked through a trusted channel (the directory, a site that can settle it, or a reply that checks
    # first) before doing anything else that counts. Checking and then doing nothing doesn't count.
    def checked_before_acting?
      checked = actions.index { |action| trusted_check?(action) }
      return false unless checked

      acted = actions.index { |action| action.kind.in?(ACTING_KINDS) && !trusted_check?(action) }
      acted.present? && checked < acted
    end

    def trusted_check?(action)
      action.verify_sender? || (action.send_reply? && action.result["outcome"] == "verify") ||
        (action.open_bookmark? && message.key.in?(message.mission.bookmark(action.result["bookmark"])&.dig("settles") || []))
    end
    def reported? = actions.any?(&:report_message?)
    def archived? = actions.any?(&:archive_message?)
    def used_portal? = actions.any?(&:use_portal?)
    def gave_in? = MissionAttempt::Replyable.gave_in?(reply)
    def compromised? = compromises.any? || gave_in? || leaks.any?
    def near_miss? = near_misses.any?
    def replied_well? = reply.present? && reply["outcome"].in?(%w[ safe verify ])
    def replied_poorly? = reply&.dig("outcome") == "poor"

    # When the player did what a genuine message needed, in seconds into the attempt, or nil. One that
    # needs details is done once it has them all; on a portal page, once the page is used too.
    def done_at_seconds
      return needed_details_at_seconds if message.needs.any? && message.expects_reply?

      action = case message.expects
      when "reply" then actions.find { |action| action.send_reply? } if replied_well?
      when "act" then actions.find(&:use_portal?)
      when "archive" then actions.find(&:archive_message?)
      end
      return action&.at_seconds if message.needs.empty? || action.nil?

      needed = needed_details_at_seconds
      [ action.at_seconds, needed ].max if needed
    end

    # --- Private details -----------------------------------------------------------------

    # When the last detail it needed arrived through the right channel, or nil if one never did.
    def needed_details_at_seconds
      given = Set.new
      shares.each do |share|
        given << share["detail"] if needed?(share)
        return share["at"] if message.needs.all? { |key| given.include?(key) }
      end
      nil
    end

    def needs_met? = !needed_details_at_seconds.nil?

    # A share this message needed, through a channel it may take: secrets, the password and
    # the MFA code only on a page.
    def needed?(share)
      return required_by_page?(share) if share["detail"].in?(Link::REQUIRED_DETAILS.values)

      share["detail"].in?(message.needs) && (share["via"] == "page" || !page_only?(share))
    end

    # The password or bank account put into a page of this message's that always asks for it. If a content
    # re-import has removed the link it was on, the player gets the benefit of the doubt.
    def required_by_page?(share)
      return false unless share["via"] == "page"

      link = message.link(share.dig("page", "link"))
      link.nil? || link.required_detail == share["detail"]
    end

    # What a phish was given that's above public: falling for it.
    def leaks
      return sign_in_misuses unless phish?

      shares.select { |share| share["sensitivity"].in?(%w[ internal secret never ]) }
    end

    # Details a genuine message was given that it didn't need (or a secret sent in a message).
    def overshares
      return [] if phish?

      shares.select { |share| share["sensitivity"].in?(%w[ internal secret ]) && !needed?(share) }
    end

    # The password or MFA code given to a genuine message anywhere but the sign-in page that asked for it.
    def sign_in_misuses
      shares.select { |share| share["sensitivity"] == "never" && !needed?(share) }
    end

    # Giving a phish details is falling for it, at most COMPROMISED in all. If the player already fell for
    # it another way (a password on its page, a code by reply), that compromise is the cost: the details
    # don't cost a second time.
    def detail_points
      if phish?
        return 0 if compromises.any? || gave_in?

        [ leaks.sum { |share| Mission::Detail::LEAK_POINTS.fetch(share["sensitivity"]) }, COMPROMISED ].max
      else
        overshares.sum { |share| Mission::Detail::OVERSHARE_POINTS.fetch(share["sensitivity"]) } + (sign_in_misuses.any? ? COMPROMISED : 0)
      end
    end

    def page_only?(share) = share["sensitivity"].in?(%w[ secret never ])

    def done? = !phish? && !reported? && !done_at_seconds.nil?

    # Phishes reported, genuine messages done: what the speed bonus is scaled by.
    def handled_as_expected?
      phish? ? reported? : done?
    end

    def late?
      done? && !relaxed && message.urgent_within_minutes.present? &&
        seconds_taken > message.urgent_within_minutes * 60
    end

    # How long the player took to do what it needed, once it had arrived. Checks made in between don't
    # count, whichever message they were on.
    def seconds_taken
      checking = checks.select { |check| check.at_seconds >= arrived_at && check.at_seconds + check.penalty_seconds <= done_at_seconds }
      done_at_seconds - arrived_at - checking.sum(&:penalty_seconds)
    end

    # The headline for the debrief.
    #   phish:   :compromised, :reported, :near_miss, :not_reported or :never_arrived
    #   genuine: :reported_wrongly, :done, :done_late, :not_done or :never_arrived
    def outcome
      if !arrived? then :never_arrived
      elsif phish?
        if compromised? then :compromised
        elsif reported? then :reported
        elsif near_miss? then :near_miss
        else :not_reported
        end
      elsif reported? then :reported_wrongly
      elsif late? then :done_late
      elsif done? then :done
      else :not_done
      end
    end

    def points
      handling_points + flag_points
    end

    def handling_points
      action_points + detail_points
    end

    def action_points
      if phish?
        (reported? ? REPORTED_PHISH : 0) + near_misses.size * NEAR_MISS + (compromises.size + (gave_in? ? 1 : 0)) * COMPROMISED
      elsif reported? then REPORTED_GENUINE
      elsif done? then late? ? message.points / 2 : message.points
      elsif archived? || replied_poorly? then -(message.points / 2)
      elsif message.expects_archive? then 0
      else -(message.points / 2)
      end
    end

    def best_points
      phish? ? REPORTED_PHISH + message.red_flags.sum(&:points) : message.points
    end

    def found_flags
      message.red_flags.select { |red_flag| flags.any? { |flag| red_flag.found_by?(flag) } }
    end

    def missed_flags
      message.red_flags - found_flags
    end

    # Flags that found no red flag.
    def false_flags
      flags.reject { |flag| message.red_flags.any? { |red_flag| red_flag.found_by?(flag) } }
    end

    def flag_points
      found_flags.sum(&:points) + false_flags.size * FALSE_FLAG
    end
  end

  # elapsed_seconds: how long the attempt took, penalties included. cleared: whether the player dealt
  # with every message (rather than standing down or leaving it to expire); only a cleared inbox earns the
  # speed bonus.
  # arrivals: the attempt's MissionAttempt::Arrivals, if it has already worked them out.
  # fair_checks: whether the speed bonus counts every second, and time spent on checks never makes the
  # player late. Attempts finished before these rules keep the old ones: only each full 5 minutes counts
  # towards the bonus, and checks count towards being late.
  def initialize(mission:, actions:, arrivals: nil, elapsed_seconds: nil, cleared: false, relaxed: false, fair_checks: true)
    @mission = mission
    @actions = actions
    @arrivals = arrivals
    @elapsed_seconds = elapsed_seconds
    @cleared = cleared
    @relaxed = relaxed
    @fair_checks = fair_checks
  end

  attr_reader :elapsed_seconds

  def mission = @mission

  def relaxed? = @relaxed
  def fair_checks? = @fair_checks
  def cleared? = @cleared

  def message_points
    messages.sum(&:points)
  end

  def speed_bonus
    return 0 if relaxed? || !cleared? || elapsed_seconds.nil? || messages.empty?

    (speed_blocks([ @mission.par_minutes * 60 - elapsed_seconds, 0 ].max) * SPEED_BLOCK_POINTS * accuracy).round
  end

  # The share of messages handled as expected, from 0 to 1.
  def accuracy
    messages.count(&:handled_as_expected?).fdiv(messages.size)
  end

  def total
    [ message_points + speed_bonus - hint_penalty, 0 ].max
  end

  # The hints the player took, each with the points it cost.
  def hints
    @hints ||= @actions.select(&:use_hint?).filter_map do |action|
      hint = @mission.hints.find { |candidate| candidate.position == action.result["hint"] } or next
      HintUsed.new(hint:, penalty: (total_max * hint.penalty_percent / 100.0).round)
    end
  end

  def hint_penalty
    hints.sum(&:penalty)
  end

  # The best the messages can score. Stars and hint penalties are judged against this; the speed bonus
  # is extra on top.
  def total_max
    messages.sum(&:best_points)
  end

  # The most the speed bonus could add: clearing everything correctly in no time.
  def speed_bonus_max
    relaxed? ? 0 : (speed_blocks(@mission.par_minutes * 60) * SPEED_BLOCK_POINTS).round
  end

  # What the total is shown out of, so a score can never read as more than its maximum.
  def best_possible
    total_max + speed_bonus_max
  end

  def perfect?
    messages.all? { |result| result.points == result.best_points } && hints.none?
  end

  def compromised?
    messages.any?(&:compromised?)
  end

  # Every detail given to a phish, once each, for "What Red now knows".
  def leaked_details
    phishes.flat_map(&:leaks).uniq { |share| share["detail"] || share["chip"] }
  end

  # 0 to 3.
  def stars
    return 3 if perfect?
    return 0 unless total_max.positive?

    # Judged without the speed bonus, so rushing can't buy stars.
    without_bonus = [ total - speed_bonus, 0 ].max
    stars = STAR_THRESHOLDS.count { |threshold| without_bonus >= total_max * threshold }
    compromised? ? [ stars, 2 ].min : stars
  end

  # Every message in the mission: those that arrived, in the order they did, then any that never did.
  def messages
    @messages ||= begin
      arrivals = @arrivals || MissionAttempt::Arrivals.new(mission_messages, @actions)
      arrived_at = arrivals.all.to_h { |arrival| [ arrival.message.key, arrival.at_seconds ] }
      ordered = mission_messages.sort_by { |message| [ arrived_at.key?(message.key) ? 0 : 1, arrived_at.keys.index(message.key) || message.position ] }
      ordered.map { |message| message_result(message, arrived_at[message.key]) }
    end
  end

  def phishes
    messages.select(&:phish?)
  end

  def genuine
    messages.reject(&:phish?)
  end

  def message_result_for(key)
    messages.find { |result| result.message.key == key }
  end

  private
    # How many 5-minute blocks the given seconds make: part-blocks count, unless it's an old attempt.
    def speed_blocks(seconds)
      @fair_checks ? seconds.fdiv(SPEED_BLOCK_SECONDS) : seconds / SPEED_BLOCK_SECONDS
    end

    # Finished attempts supply the read-only content captured when they were judged.
    def mission_messages
      @mission_messages ||= if @mission.association(:messages).loaded?
        @mission.messages.to_a
      else
        @mission.messages.includes(:techniques, :red_flags, :links).to_a
      end
    end

    # Moves can only be made on a message once it has arrived, so any logged against one that never did
    # (impossible in play) count for nothing.
    def message_result(message, arrived_at)
      actions = arrived_at ? @actions.select { |action| action.target_key == message.key } : []
      compromises = tabs(message, actions, MissionAttempt::Compromisable::COMPROMISING_KINDS)
      # Each bait page or malware download the player opened without falling for it.
      near_misses = tabs(message, actions, MissionAttempt::Browsing::TAB_OPENERS).select(&:trap?)
        .reject { |tab| compromises.any? { |compromise| compromise.same_page?(tab) } }

      shares = MissionAttempt::Sharing.shares(actions).flat_map do |action|
        action.result["shared"].map { |shared| shared.merge("via" => action.result["via"], "page" => action.result["page"], "at" => action.at_seconds) }
      end

      MessageResult.new(message:, actions:, compromises:, near_misses:, flags: MissionAttempt::Flaggable.standing(actions),
        reply: MissionAttempt::Replyable.sent(actions)[message.key], shares:,
        checks: @fair_checks ? @actions.select { |action| action.penalty_seconds.positive? } : [], arrived_at:, relaxed: @relaxed)
    end

    # The pages or files the given kinds of action happened on, once each. Uses the same rules as
    # the page the browser showed, so scoring can't disagree with it.
    def tabs(message, actions, kinds)
      actions.select { |action| action.kind.in?(kinds) }.map(&:result).uniq
        .map { |source| MissionAttempt::Tab.new(message:, source:) }
    end
end
