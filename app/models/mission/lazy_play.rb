# Plays a mission with strategies that take no care at all, to check they never pay: reporting
# everything, archiving everything, standing down at once, and flagging every sentence then reporting
# everything. Each must score below one star, and below a careful player. The importer runs this for
# every mission, and the scorecard tests run it on the fixtures.
#
# A mission whose messages ask for private details is also played three ways with them: sharing
# everything with everyone, and sharing whatever's asked (the careless player who gives each asker what
# it requests) must also score below one star; sharing nothing at all must earn fewer stars than
# careful play, so refusing everything never works either.
#
# It's also played by someone who judges each message only by the page it opens (judge_the_page): they
# trust some looks and not others, give each page they trust what it asks for and press its button, and
# report any message with a page they don't. A message with nothing to open tells them nothing, so it's
# archived. Every way of choosing which looks to trust is tried, both counting attachments as pages and
# ignoring them, and the best must score below one star, so no rule about what pages look like can stand in for reading the message and the address.
#
# In a mission with the AI assistant, it's also played by someone who judges each message only by
# whether its summary suggests doing something (judge_the_summary), trusting the messages with a
# suggestion or the ones without. They do whatever a message they trust asks, and report the rest. The
# better of the two must score below one star.
#
# Lazy play is scored at its best: in timed mode, as fast as possible (a cleared inbox in no time
# earns the most speed bonus there is).
class Mission::LazyPlay
  STRATEGIES = %i[ report_everything archive_everything stand_down_at_once flag_every_sentence_then_report judge_the_page ].freeze
  SUMMARY_STRATEGIES = %i[ judge_the_summary ].freeze
  DETAIL_STRATEGIES = %i[ share_everything_with_everyone share_whatever_asked ].freeze

  def initialize(mission)
    @mission = mission
    # Messages already loaded may only exist in memory, as in a practice round.
    @messages = (mission.association(:messages).loaded? ? mission.messages : mission.messages.includes(:red_flags, :links)).to_a
  end

  # The strategies that score one star or more, or at least as well as careful play, with their scorecards.
  def exploits
    best = careful
    strategies = STRATEGIES + (@mission.asks_for_details? ? DETAIL_STRATEGIES : []) +
      (@mission.assistant? ? SUMMARY_STRATEGIES : [])
    found = strategies.to_h { |strategy| [ strategy, scorecard(strategy) ] }
      .select { |_, card| card.stars >= 1 || card.total >= best.total }
    if @mission.asks_for_details?
      nothing = scorecard(:share_nothing)
      found[:share_nothing] = nothing if nothing.stars >= best.stars || nothing.total >= best.total
    end
    found
  end

  def scorecard(strategy)
    return judging_the_page if strategy == :judge_the_page
    return judging_the_summary if strategy == :judge_the_summary

    actions = case strategy
    when :stand_down_at_once then [ action("stand_down", nil) ]
    when :share_nothing then careful_actions(share: false)
    when *DETAIL_STRATEGIES then sharing(strategy)
    else deal_with_everything(strategy)
    end
    score(actions, cleared: strategy != :stand_down_at_once)
  end

  # Every message handled as it should be, with every red flag found.
  def careful
    score(careful_actions, cleared: true)
  end

  private
    def careful_actions(share: true)
      actions = []
      until (pending = pending(actions)).empty?
        pending.each { |message| actions.concat(careful_moves(message, share:)) }
      end
      actions
    end

    # Careful handling, except for what's shared: everything with every message that has somewhere to
    # put it, or (whatever's asked) each phish gets what it wants and is archived, unsuspected.
    def sharing(strategy)
      actions = []
      until (pending = pending(actions)).empty?
        pending.each do |message|
          if strategy == :share_everything_with_everyone
            actions.concat(share(message, details))
            actions.concat(careful_moves(message, share: false))
          elsif message.phish?
            actions.concat(share(message, asked_for(message)))
            actions << action("archive_message", message)
          else
            actions.concat(careful_moves(message))
          end
        end
      end
      actions
    end

    # The best score from any choice of looks to trust, whether or not attachments are opened too.
    def judging_the_page
      [ method(:tabs), method(:link_tabs) ].flat_map { |pages_of|
        looks = @messages.flat_map { |message| pages_of.(message).map(&:landing) }.uniq & Link::ACTION_TEMPLATES
        choices = (0..looks.size).flat_map { |size| looks.combination(size).to_a }
        choices.map { |trusted| score(judging(trusted, pages_of), cleared: true) }
      }.max_by { |card| [ card.stars, card.total ] }
    end

    def judging(trusted, pages_of)
      actions = []
      until (pending = pending(actions)).empty?
        pending.each do |message|
          pages = pages_of.(message).select { |tab| tab.landing.in?(Link::ACTION_TEMPLATES) }
          if pages.all? { |tab| tab.landing.in?(trusted) }
            pages.each { |tab| actions.concat(press(tab)) }
            actions << action("archive_message", message)
          else
            actions << action("report_message", message)
          end
        end
      end
      actions
    end

    def judging_the_summary
      [ true, false ].map { |trusted| score(judging_suggestions(trusted), cleared: true) }.max_by { |card| [ card.stars, card.total ] }
    end

    # trusted: whether it's the messages with a suggestion that are trusted, or the ones without.
    def judging_suggestions(trusted)
      actions = []
      until (pending = pending(actions)).empty?
        pending.each do |message|
          if message.suggestion.present? != trusted
            actions << action("report_message", message)
          elsif message.legit?
            actions.concat(careful_moves(message))
          else
            link_tabs(message).select { |tab| tab.landing.in?(Link::ACTION_TEMPLATES) }.each { |tab| actions.concat(press(tab)) }
            reply = message.replies.find { |option| option["outcome"] == "compromise" }
            actions << action("send_reply", message, result: reply) if reply
            actions << action("archive_message", message)
          end
        end
      end
      actions
    end

    # Every page a message can open: its links, then its attachments.
    def tabs(message)
      link_tabs(message) + message.attachments.map { |attachment| MissionAttempt::Tab.new(message:, source: { "attachment" => attachment["id"] }) }
    end

    def link_tabs(message)
      message.links.map { |link| MissionAttempt::Tab.new(message:, source: { "link" => link.key }) }
    end

    # Giving a page everything it asks for, and pressing its button.
    def press(tab)
      given = tab.fields.any? ? [ share_action(tab.message, tab.fields, "via" => "page", "page" => tab.source) ] : []
      given + [ action(tab.press_kind, tab.message, result: tab.source) ]
    end

    def deal_with_everything(strategy)
      actions = []
      until (pending = pending(actions)).empty?
        pending.each do |message|
          actions.concat(every_sentence(message)) if strategy == :flag_every_sentence_then_report
          actions << action(strategy == :archive_everything ? "archive_message" : "report_message", message)
        end
      end
      actions
    end

    def pending(actions)
      handled = actions.select(&:handling?).map(&:target_key)
      MissionAttempt::Arrivals.new(@messages, actions).messages.reject { |message| message.key.in?(handled) }
    end

    def careful_moves(message, share: true)
      return message.red_flags.map { |red_flag| flag(message, red_flag_flag(red_flag)) } + [ action("report_message", message) ] if message.phish?

      needed = share ? message.needs.filter_map { |key| detail(key) } : []
      moves = case message.expects
      when "act" then share(message, needed) + [ action("use_portal", message) ]
      when "reply"
        reply = message.replies.find { |reply| reply["outcome"].in?(%w[ safe verify ]) }
        share(message, needed) + (message.needs.empty? ? [ action("send_reply", message, result: reply) ] : [])
      else []
      end
      moves + [ action("archive_message", message) ]
    end

    # Sharing details with a message: on its page if it has a portal or sign-in page, otherwise
    # in its Send details box if it has replies. A message with neither can't be given anything.
    def share(message, given)
      return [] if given.empty?

      form = message.links.find(&:form?)
      via = if form then "page"
      elsif message.replies.any? then "reply"
      end
      return [] unless via

      [ share_action(message, given, { "via" => via, "page" => ({ "link" => form.key } if form) }.compact) ]
    end

    def share_action(message, given, how)
      shared = given.map { |detail| { "chip" => detail.key, "label" => detail.label, "detail" => detail.key, "sensitivity" => detail.sensitivity } }
      action("share_details", message, result: how.merge("shared" => shared))
    end

    # What a phish asks for: the details it wants, and any its page always asks for (the password).
    def asked_for(message)
      (message.wants + message.links.filter_map(&:required_detail)).uniq.filter_map { |key| detail(key) }
    end

    def details
      @details ||= @mission.details
    end

    def detail(key)
      details.find { |detail| detail.key == key }
    end

    def every_sentence(message)
      message.paragraphs.values.flat_map do |paragraph|
        paragraph.sentences.filter_map do |sentence|
          from, to = paragraph.trim(sentence.from, sentence.to)
          flag(message, MissionAttempt::Flag.new(anchor: paragraph.anchor, from:, to:)) if from
        end
      end
    end

    def red_flag_flag(red_flag)
      if red_flag.quote?
        MissionAttempt::Flag.new(anchor: red_flag.anchor, from: red_flag.quote_start, to: red_flag.quote_end)
      else
        MissionAttempt::Flag.new(anchor: red_flag.anchor, from: nil, to: nil)
      end
    end

    def flag(message, flag)
      action("flag_element", message, result: flag.to_result)
    end

    def action(kind, message, result: {})
      AttemptAction.new(kind:, target_key: message.is_a?(Message) ? message.key : message, at_seconds: 0, penalty_seconds: 0, result: result || {})
    end

    def score(actions, cleared:)
      MissionAttempt::Scorecard.new(mission: @mission, actions:, elapsed_seconds: 0, cleared:, relaxed: false)
    end
end
