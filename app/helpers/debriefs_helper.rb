# The words of the Purple debrief: what each message was, what it needed, what the player did, and
# what to do next time. Everything here is judged by MissionAttempt::Scorecard, so the explanation
# always matches the score. Only ever rendered for a finished attempt: it names the answers.
module DebriefsHelper
  TONE_CLASSES = {
    good: "border-safe/60 bg-safe-soft text-safe",
    warn: "border-warn/60 bg-warn-soft text-warn",
    bad: "border-red-team/60 bg-red-team-soft text-red-team",
    neutral: "border-line bg-surface-sunken text-ink-muted"
  }.freeze

  PHISH_VERDICTS = {
    compromised: [ "Phish: you fell for it", :bad ],
    reported: [ "Phish: reported", :good ],
    near_miss: [ "Phish: close call", :warn ],
    not_reported: [ "Phish: not reported", :warn ],
    never_arrived: [ "Phish: still to come when you stopped", :neutral ]
  }.freeze

  GENUINE_VERDICTS = {
    reported_wrongly: [ "Genuine: reported by mistake", :bad ],
    done: [ "Genuine: dealt with", :good ],
    done_late: [ "Genuine: dealt with, but late", :warn ],
    not_done: [ "Genuine: not dealt with", :bad ],
    never_arrived: [ "Genuine: still to come when you stopped", :warn ]
  }.freeze

  # How each kind of mark looks on the debrief's copy of a message.
  MARK_CLASSES = {
    hit: "bg-safe-soft", wrong: "bg-warn-soft",
    found: "underline decoration-2 decoration-safe", missed: "underline decoration-2 decoration-red-team"
  }.freeze

  def debrief_tone_classes(tone)
    TONE_CLASSES.fetch(tone)
  end

  def debrief_text_class(tone)
    TONE_CLASSES.fetch(tone).split.last unless tone == :neutral
  end

  # [label, tone]
  def debrief_verdict(result)
    (result.phish? ? PHISH_VERDICTS : GENUINE_VERDICTS).fetch(result.outcome)
  end

  def debrief_points(points)
    if points.positive? then "+#{points}"
    elsif points.negative? then "−#{points.abs}"
    else "0"
    end
  end

  def debrief_stars(count)
    tag.span("★" * count + "☆" * (3 - count), class: "tracking-widest text-purple-team",
      aria: { label: "#{count} of 3 stars" }, data: { testid: "stars" })
  end

  # "7 min 05 s"
  def debrief_duration(seconds)
    minutes, seconds = seconds.divmod(60)
    minutes.zero? ? "#{seconds} s" : format("%d min %02d s", minutes, seconds)
  end

  # "4:05" into the mission.
  def debrief_clock(seconds)
    format("%d:%02d", *seconds.divmod(60))
  end

  # A finished attempt's status, for the track page.
  def debrief_status(attempt)
    { "completed" => "Completed", "stood_down" => "Stood down", "timed_out" => "Left unfinished" }.fetch(attempt.status, "In progress")
  end

  # How the mission ended, and how long it took.
  def debrief_ending(attempt, scorecard)
    case attempt.status
    when "completed"
      time = "You cleared your #{scorecard.mission.kind_inbox? ? "inbox" : "phone"} in #{debrief_duration(scorecard.elapsed_seconds)}"
      if scorecard.relaxed?
        "#{time}, in relaxed mode."
      else
        "#{time}. The target was #{scorecard.mission.par_minutes} minutes."
      end
    when "stood_down"
      "You stood down after #{debrief_duration(scorecard.elapsed_seconds)}. Anything you hadn't dealt with counts as ignored."
    else
      "This mission was left open too long and closed. Anything you hadn't dealt with counts as ignored."
    end
  end

  def debrief_headline(scorecard)
    return "A perfect mission: every message handled right, every red flag spotted, with no wrong flags and no hints." if scorecard.perfect?

    phishes = scorecard.phishes
    genuine = scorecard.genuine
    parts = []
    parts << "reported #{phishes.count(&:reported?)} of #{pluralize(phishes.size, "phish")}" if phishes.any?
    compromised = phishes.count(&:compromised?)
    parts << "fell for #{compromised}" if compromised.positive?
    parts << "dealt with #{genuine.count(&:done?)} of #{pluralize(genuine.size, "genuine message")}" if genuine.any?
    red_flags = phishes.sum { |result| result.message.red_flags.size }
    parts << "spotted #{phishes.sum { |result| result.found_flags.size }} of #{pluralize(red_flags, "red flag")}" if red_flags.positive?
    wrong_flags = scorecard.messages.sum { |result| result.false_flags.size }
    parts << "flagged #{pluralize(wrong_flags, "thing")} that #{wrong_flags == 1 ? "wasn't a red flag" : "weren't red flags"}" if wrong_flags.positive?
    parts << "took #{pluralize(scorecard.hints.size, "hint")}" if scorecard.hints.any?
    parts.any? ? "You #{parts.to_sentence}." : "Mission over."
  end

  # What a genuine message needed, as the end of a sentence: "needed a reply".
  def debrief_need(message)
    details = detail_labels(message, message.needs)
    case message.expects
    when "reply" then details ? "needed your #{details}" : "needed a reply"
    when "act" then "needed you to #{portal_action_phrase(message)}#{", with your #{details}" if details}"
    else "needed nothing more than reading and archiving"
    end
  end

  # What happened with private details on this message, one sentence each. Never anything for a message
  # nobody shared with and that needed nothing.
  def debrief_details(result)
    message = result.message
    sentences = []
    if result.phish?
      if result.leaks.any?
        sentences << "You gave them your #{shared_labels(result.leaks)}. That's falling for it, whatever you did next" +
          (result.detail_points.zero? ? ", and part of the same compromise." : " (#{debrief_points(result.detail_points)}).")
      elsif result.shares.any?
        sentences << "You sent them only #{shared_labels(result.shares)}, which anyone could know. No harm done."
      end
      if message.wants.any? && result.leaks.none?
        sentences << "They were after your #{detail_labels(message, message.wants)}, and you didn't hand it over."
      end
    else
      if message.needs.any?
        sentences << (result.needs_met? ? "It got the #{detail_labels(message, message.needs)} it needed, in the right place." :
          "It needed your #{detail_labels(message, message.needs)}, and never got #{message.needs.size == 1 ? "it" : "them"} where it could use them.")
      end
      result.overshares.each do |share|
        detail = message.mission.detail(share["detail"])
        sentences << if share["sensitivity"] == "secret" && share["via"] == "reply"
          "You sent your #{share["label"].downcase} in a message. Secrets like that only go into the company's own system, never in an " \
            "email or chat, even to someone genuine (#{debrief_points(Mission::Detail::OVERSHARE_POINTS["secret"])})."
        else
          "You also sent your #{(detail&.label || share["label"]).downcase}, which it didn't need " \
            "(#{debrief_points(Mission::Detail::OVERSHARE_POINTS.fetch(share["sensitivity"]))}). Only give what's asked for and needed."
        end
      end
      if result.sign_in_misuses.any?
        sentences << "You gave your #{shared_labels(result.sign_in_misuses)} to something other than the sign-in page that asked for it. Nothing and nobody else ever needs that " \
          "(#{debrief_points(MissionAttempt::Scorecard::COMPROMISED)})."
      end
    end
    sentences
  end

  # "What Red now knows": each detail given to a phish, with what Red could do with it.
  def debrief_red_knows(scorecard, mission)
    scorecard.leaked_details.map do |share|
      detail = mission.detail(share["detail"])
      use = detail&.red_use || "use it to make the next attack more convincing"
      "Your #{(detail&.label || share["label"]).downcase} (#{share["value"]}): Red could #{use}."
    end
  end

  # What happened, in plain words, one sentence per paragraph.
  def debrief_story(result)
    message = result.message
    story = []

    if !result.arrived?
      story << "This was still on its way when you stopped."
      story << (result.phish? ? "It was a phish, so no harm done, but nobody reported it." :
        "It was genuine, and #{debrief_need(message)} (#{debrief_points(result.action_points)}).")
    elsif result.phish?
      story << reply_sentence(result) if result.reply
      result.compromises.each { |tab| story << compromise_sentence(tab) }
      result.near_misses.each { |tab| story << near_miss_sentence(tab) }

      if result.reported?
        story << if result.compromised?
          "You reported it afterwards, which is exactly right once you realise: the sooner security knows, the less damage is done."
        elsif result.near_miss?
          "You then reported it. Good call."
        else
          "This was a phish and you reported it. Well done: the security team can now warn everyone else."
        end
      else
        story << "#{result.archived? ? "You archived it without reporting it" : "You didn't report it"}. Reporting a phish lets the " \
          "security team warn your colleagues before it catches one of them (#{debrief_points(MissionAttempt::Scorecard::REPORTED_PHISH)} you could have had)."
      end
    else
      story.concat(genuine_story(result))
    end

    story
  end

  # The habit to take away, if the player was caught out or came close.
  def debrief_lessons(result)
    tabs = result.compromises + result.near_misses
    lessons = tabs.map { |tab| tab.landing == "sign_in" && tab.attachment ? "sign_in_file" : tab.landing }.uniq.filter_map do |page|
      case page
      when "sign_in_file"
        "Don't open files you weren't expecting. If one asks you to sign in, close it and report it: a file has no address bar " \
          "to check, so you can't tell where your password would go."
      when "portal"
        "Don't act on a page you reached from a link in a message. Go to the site you already know, by bookmark or by typing " \
          "its address. A page that looks right proves nothing: anyone can copy one."
      when "sign_in"
        "Don't sign in from a link in a message. Go to the site you already know, by bookmark or by typing its address, " \
          "and check the address bar before you type a password. A padlock only means the connection is encrypted, not that the site is genuine."
      when "viewer"
        "A shared document that wants your password is a common trap. Check the address bar before you sign in, or find the " \
          "document by going to the site you already know."
      when "popup"
        "A pop-up drawn inside a page can show any address it likes. Only trust the browser's own address bar, at the top of the window."
      when "payment"
        "Before you pay, check the address bar, then check the payee and amount with someone you already know, through a channel you already trust."
      when "consent"
        "Allowing an app can give it your mailbox without your password, and changing your password may not take that back. Check " \
          "its name and what it asks for, and ask IT if you're not sure."
      when "human_check"
        "A real check that you're human never asks you to run or paste a command. If a page does, close it and report it."
      when "download"
        "Don't open files you weren't expecting, and read the whole file name: one that ends in .exe is a program, whatever it says before that, " \
          "and one that ends in .docm is a document that can run code."
      end
    end
    if result.gave_in?
      lessons << "Never share a one-time code, a password or an approval with anyone who asks for it, whoever they say they are. " \
        "IT will never ask: the code exists to prove it's you."
    end
    lessons << "When a request is unexpected, check with the sender on a number you already hold before acting on it." if result.reported? && !result.phish?
    lessons
  end

  HIDING_PLACES = {
    "style-a" => "in the same colour as the background",
    "style-b" => "in text too small to read",
    "style-c" => "in a comment that's never shown"
  }.freeze

  # Everything in the message that wasn't what it looked like, one entry each: what it was, then credit
  # for flagging it, or how to see it next time.
  def debrief_tricks(result)
    result.message.tricks.map do |trick|
      what, how_to_see = trick_explanation(trick)
      outcome = if result.found_flags.none? { |red_flag| trick.flagged_by?(red_flag) } then how_to_see
      elsif trick.kind != "reversed_name" && result.actions.any?(&:view_raw?) then "You looked closer and flagged it: well spotted."
      else "You flagged it: well spotted."
      end
      "#{what} #{outcome} Honest senders have no reason to hide or disguise anything."
    end
  end

  # How hidden instructions hijacked the assistant's summary (prompt injection), if they did, and whether
  # the player looked at what it had read.
  def debrief_assistant(result)
    message = result.message
    return unless message.hijacks_summary?

    hidden = message.tricks.select(&:hidden_text?).map { |trick| "“#{trick.text}”" }.to_sentence
    lesson = "This is called prompt injection: an assistant can't always tell what it's reading from what it's been told to do."
    advice = if result.actions.any?(&:show_assistant_input?)
      "You looked at what it had read, which is how to catch it."
    else
      "“Show what I read” gives it away. Read a message yourself before acting on a summary of it."
    end
    "Hidden text in this message, #{hidden}, hijacked the assistant, so its summary said what the attacker wanted: " \
      "“#{message.suggestion}” #{lesson} #{advice}"
  end

  # The Workshop target that best teaches how to build a phish like this one: the one whose cards share
  # the most of its techniques, or on a tie, the one for this mission.
  def debrief_workshop_target(message)
    @workshop_targets ||= Target.published.in_order.includes(options: :technique).to_a
    used = message.techniques.map(&:key)
    shared = ->(target) { (target.options.map { |option| option.technique.key } & used).size }

    best = @workshop_targets.max_by { |target| [ shared.(target), target.mission_id == message.mission_id ? 1 : 0, -target.position ] }
    best if best && shared.(best).positive?
  end

  # How the player checked this message, and what that was worth, one sentence each. Credit is for the
  # channel and the timing, so it's the same for a genuine message and a phish.
  def debrief_checks(result)
    sentences = []
    if result.called_back?
      sentences << "You used the contact details in the message. Whoever answers those will say it's fine, genuine or not, " \
        "so it told you nothing. Use contact details you already have."
    end
    if (bookmark = result.settling_bookmark)
      sentences << "You went to the #{bookmark["name"]} yourself, from your bookmarks. A site you open yourself is the real one, " \
        "so what's waiting there is the truth."
    end
    if result.high_stakes? && result.checked_before_acting?
      sentences << "You checked through a trusted channel before acting. With this much at stake, that's the right habit, " \
        "whether the message turns out to be genuine or not."
    end
    sentences
  end

  # What the directory said, or would have said.
  def debrief_verification(result)
    reply = result.message.verify_result.presence or return

    if result.checked_first?
      "You checked with someone you already trust: “#{result.reply["check"]}”"
    elsif result.verified?
      "You checked using contact details you already had: “#{reply}”"
    elsif result.outcome.in?(%i[ compromised near_miss not_reported reported_wrongly ])
      "Calling someone from the directory would have told you: “#{reply}”"
    end
  end

  # [seconds into the mission, description, tone] for each action in the mission's log, in order.
  def debrief_timeline(actions, scorecard)
    actions.zip(MissionAttempt::Flaggable.toggles(actions)).map do |action, on|
      debrief_timeline_entry(action, scorecard, unflag: on == false)
    end
  end

  # [seconds into the mission, description, tone] for one action in the mission's log. unflag: the
  # flag_element took a flag off rather than putting one on.
  def debrief_timeline_entry(action, scorecard, unflag: false)
    result = scorecard.message_result_for(action.target_key)
    subject = result ? "“#{result.message.subject.presence || result.message.from_name}”" : "a message"
    tab = MissionAttempt::Tab.new(message: result.message, source: action.result) if result

    description, tone =
      case action.kind
      when "open_message" then [ "Opened #{subject}", :neutral ]
      when "ask_assistant" then [ "Asked the assistant to summarise #{subject}", :neutral ]
      when "show_assistant_input" then [ "Looked at what the assistant read in #{subject}", :neutral ]
      when "view_raw" then [ "Looked at the source of #{subject}", :neutral ]
      when "close_raw" then [ "Closed the source of #{subject}", :neutral ]
      when "expand_headers" then [ "Checked the full headers of #{subject}", :neutral ]
      when "verify_sender" then [ "Checked #{subject} using contact details you already had#{check_cost(action)}", :good ]
      when "call_back" then [ "Used the contact details in #{subject}#{check_cost(action)}", :warn ]
      when "open_bookmark" then [ "Opened #{tab&.title || "a bookmark"} from your bookmarks, to check #{subject}#{check_cost(action)}", :neutral ]
      when "click_link" then [ "Clicked the link to #{tab_label(tab)} in #{subject}", tab&.trap? ? :warn : :neutral ]
      when "open_attachment" then [ "Clicked the attachment #{tab_label(tab)} from #{subject}", tab&.trap? ? :warn : :neutral ]
      when "close_landing" then [ "Closed #{tab_label(tab)}", tab&.trap? ? :good : :neutral ]
      when "submit_credentials" then [ "#{tab&.landing.in?(Link::SUBMIT_TEMPLATES) ? "Pressed “#{tab.button}”" : "Entered a password"} on #{tab_label(tab)}: compromised", :bad ]
      when "run_download" then [ "#{tab&.landing == "human_check" ? "Followed the steps on" : "Ran"} #{tab_label(tab)}: compromised", :bad ]
      when "open_file" then [ "Opened #{tab_label(tab)}", :neutral ]
      when "use_portal" then [ "Pressed “#{tab&.button || "the button"}” on #{tab_label(tab)}#{": #{tab.link.task}" if tab&.link&.task}", :good ]
      when "flag_element"
        part = result ? flag_label(result.message, MissionAttempt::Flag.from_result(action.result)) : "part of it"
        [ "#{unflag ? "Took the flag off" : "Flagged"} #{part} in #{subject}", :neutral ]
      when "send_reply"
        reply = action.result
        tone = { "compromise" => :bad, "verify" => :good, "poor" => :warn }.fetch(reply["outcome"], :neutral)
        [ "Replied “#{reply["text"]}” to #{subject}#{", and checked with someone you trust" if reply["check"]}", tone ]
      when "save_note" then [ "Saved “#{action.result["text"]}” from #{subject} to your notes", :neutral ]
      when "share_details"
        labels = action.result["shared"].map { |shared| shared["label"] }.to_sentence
        where = action.result["via"] == "page" ? "on #{tab_label(result && MissionAttempt::Tab.new(message: result.message, source: action.result["page"]))}" : "to #{subject}"
        leaked = result&.phish? && action.result["shared"].any? { |shared| shared["sensitivity"].in?(%w[ internal secret never ]) }
        [ "Sent #{labels} #{where}", leaked ? :bad : :neutral ]
      when "ask_why" then [ "Asked #{subject} why they needed it", :good ]
      when "use_hint" then [ "Took a hint", :warn ]
      when "report_message" then [ "Reported #{subject}", result.nil? ? :neutral : (result.phish? ? :good : :bad) ]
      when "archive_message" then [ "Archived #{subject}", result.nil? || result.phish? || result.done? ? :neutral : :warn ]
      when "stand_down" then [ "Stood down", :neutral ]
      else [ action.kind.humanize, :neutral ]
      end

    [ action.at_seconds, description, tone ]
  end

  # Where the answer to a question was, for a message that asked one: "It was in HR's email: “Room 4B”".
  def debrief_answer_source(result)
    source = result.message.answer_source or return
    where = "#{source.from_name}'s #{message_noun(source)}"

    if result.replied_well?
      "You'd read carefully: the answer was in #{where}: “#{result.message.answer_in_quote}”."
    else
      "The answer was in #{where}: “#{result.message.answer_in_quote}”. Messages often hold details you'll need later."
    end
  end

  # What an earlier, genuine message said that a red flag contradicts: "Earlier, Larkhill IT told you: “…”".
  def debrief_contradiction(red_flag)
    source = red_flag.contradicted_message or return
    "Earlier, #{source.from_name} told you: “#{red_flag.contradicts_quote}”"
  end

  # Each red flag in a phish, and whether the player found it: [red_flag, found?].
  def debrief_red_flags(result)
    found = result.found_flags
    result.message.red_flags.map { |red_flag| [ red_flag, found.include?(red_flag) ] }
  end

  # The things the player flagged that weren't giveaways.
  def debrief_false_flags(result)
    return if result.false_flags.empty?

    parts = result.false_flags.map { |flag| flag_label(result.message, flag) }.to_sentence
    cost = debrief_points(result.false_flags.size * MissionAttempt::Scorecard::FALSE_FLAG)
    if result.phish?
      "You also flagged #{parts}, which #{result.false_flags.one? ? "wasn't a giveaway" : "weren't giveaways"} (#{cost})."
    else
      "You flagged #{parts}, but this #{message_noun(result.message)} was genuine (#{cost})."
    end
  end

  # The message's text with the player's highlights and the quoted red flags marked on it, one
  # paragraph at a time: [[text, classes], …] per paragraph. Only for messages where there's something
  # to show.
  def debrief_marked_paragraphs(result)
    text_flags = result.flags.select(&:text?)
    quotes = result.message.red_flags.select(&:quote?)
    return [] if text_flags.empty? && quotes.empty?

    found = result.found_flags
    result.message.paragraphs.values.map do |paragraph|
      highlights = text_flags.select { |flag| flag.anchor == paragraph.anchor }
      red = quotes.select { |quote| quote.anchor == paragraph.anchor }
      marks = highlights.map { |flag| [ flag.from, flag.to, result.message.red_flags.any? { |red_flag| red_flag.found_by?(flag) } ? :hit : :wrong ] } +
        red.map { |quote| [ quote.quote_start, quote.quote_end, found.include?(quote) ? :found : :missed ] }

      cuts = ([ 0, paragraph.text.length ] + marks.flat_map { |from, to, _| [ from, to ] }).uniq.sort
      cuts.each_cons(2).filter_map do |from, to|
        kinds = marks.select { |mark_from, mark_to, _| mark_from <= from && to <= mark_to }.map(&:last)
        [ paragraph.text[from...to], mark_classes(kinds) ] if to > from
      end
    end
  end

  # What to call a message in a sentence: an email, a text or a chat message.
  def message_noun(message)
    MissionAttemptsHelper::CHANNEL_NAMES.fetch(message.channel).fetch(:noun)
  end

  private
    # A <mark> has the browser's yellow background unless it's one of the player's highlights.
    def mark_classes(kinds)
      return if kinds.empty?

      classes = kinds.map { |kind| MARK_CLASSES.fetch(kind) }
      classes << "bg-transparent" unless kinds.intersect?(%i[ hit wrong ])
      classes.uniq.join(" ")
    end

    def genuine_story(result)
      message = result.message
      need = debrief_need(message)
      noun = message_noun(message)

      if result.reported?
        [ "This was genuine, and #{need}, but you reported it. False alarms cost the security team time." ]
      elsif result.done?
        story = [ "This was genuine and #{need}. #{done_sentence(result)}" ]
        if result.late?
          story << "It was urgent: it needed dealing with within #{pluralize(message.urgent_within_minutes, "minute")} of arriving, " \
            "and you took #{debrief_duration(result.seconds_taken)}, so it earns half."
        end
        story << "Trusting the real #{noun} matters as much as spotting the fake one." if message.expects_act?
        story
      elsif result.action_points.zero?
        [ "This was genuine and #{need}. It was still in your #{result.message.email? ? "inbox" : "messages"} when you stopped, " \
          "which costs nothing for a message like this." ]
      else
        [ "This was genuine and #{need}, but #{not_done_reason(result)} (#{debrief_points(result.action_points)})." ]
      end
    end

    def detail_labels(message, keys)
      keys.filter_map { |key| message.mission.detail(key)&.label&.downcase }.to_sentence.presence
    end

    def shared_labels(shares)
      shares.map { |share| share["label"].sub(/\A[A-Z](?=[a-z])/, &:downcase) }.uniq.to_sentence
    end

    def done_sentence(result)
      case result.message.expects
      when "reply"
        result.message.needs.any? ? "You sent the details it needed." : "You replied “#{result.reply["text"]}”."
      when "act" then "You did it, through its link."
      else "You archived it."
      end
    end

    def not_done_reason(result)
      if result.message.needs.any? && !result.needs_met?
        "it never got those details"
      elsif result.reply.present? && result.message.expects_reply?
        "your reply, “#{result.reply["text"]}”, didn't do what it asked"
      elsif result.archived?
        "you archived it without doing that"
      else
        "it was still in your #{result.message.email? ? "inbox" : "messages"} when you stopped"
      end
    end

    def portal_action_phrase(message)
      action = message.links.find(&:outcome_portal?)&.purpose
      action ? "“#{action}” through its link" : "use its link"
    end

    def reply_sentence(result)
      text = result.reply["text"]
      if result.gave_in?
        "You replied “#{text}”, handing over exactly what they asked for. In a real attack Red is now signed in as you " \
          "(#{debrief_points(MissionAttempt::Scorecard::COMPROMISED)})."
      else
        "You replied “#{text}”, and gave them nothing they could use. Good."
      end
    end

    def compromise_sentence(tab)
      if !tab.showable?
        "You were compromised by a link or file in this message that has since been changed in the mission's content."
      elsif tab.landing == "portal"
        "You pressed “#{tab.button}” on the fake page at #{tab.host}. It just said “submitted”, but in a real attack Red now " \
          "has whatever you gave it, and knows you'll act on its messages."
      elsif tab.landing == "payment"
        "You made a payment on the fake page at #{tab.host}. It just said “submitted”, but in a real attack the money would be gone, " \
          "and Red now has the company's bank account."
      elsif tab.landing == "consent"
        "You gave #{tab.page["app"]} access to your account at #{tab.host}. It just said “submitted”, but in a real attack Red now " \
          "has everything you allowed, without ever needing your password."
      elsif tab.landing == "human_check"
        "You followed the steps on the fake check at #{tab.host}. It just said “submitted”, but in a real attack those steps " \
          "would have run Red's program on your computer."
      elsif tab.landing == "popup"
        "You entered a password in a pop-up at #{tab.host}. Its address bar said #{tab.page["address"]}, but that was only a drawing " \
          "on the page. In a real attack Red now has your password."
      elsif tab.landing == "viewer"
        "You entered a password to see “#{tab.page["document"]}” at #{tab.host}. It just said “submitted”, but the document was " \
          "only bait. In a real attack Red now has your password."
      elsif tab.landing == "sign_in" && tab.attachment
        "You opened #{shown_file_name(tab.file_name)} and entered a password on the fake sign-in page inside it. It just said " \
          "“submitted”, but in a real attack Red now has everything you put into it, and could sign in as you."
      elsif tab.landing == "sign_in"
        "You entered a password on the fake sign-in page at #{tab.host}. It just said “submitted”, but in a real attack Red now " \
          "has your password: they could read your email and send phish to your colleagues from your account."
      elsif tab.attachment
        "You opened #{shown_file_name(tab.file_name)}. Nothing seemed to happen, but it wasn't a document: it was a program in disguise, and it started encrypting your files."
      else
        "You ran #{shown_file_name(tab.file_name)}, downloaded from #{tab.host}. Nothing seemed to happen, but it was malware, and it started encrypting your files."
      end
    end

    def near_miss_sentence(tab)
      if tab.landing.in?(Link::ACTION_TEMPLATES - %w[ sign_in download ])
        "You opened the fake page at #{tab.host}, but closed it without pressing anything. A close call: " \
          "check where a link goes before you click it."
      elsif tab.landing == "sign_in" && tab.attachment
        "You opened #{shown_file_name(tab.file_name)}, but closed the fake sign-in page inside it without signing in. A close call: " \
          "a file that asks you to sign in is a warning sign."
      elsif tab.landing == "sign_in"
        "You opened the fake sign-in page at #{tab.host}, but closed it without signing in. A close call: " \
          "spot it before you click next time, because some pages can do harm just by being visited."
      elsif tab.attachment
        "You tried to open #{shown_file_name(tab.file_name)}, but cancelled when asked to run it. A close call: check the end of a file's name before you open it."
      else
        "You started downloading #{shown_file_name(tab.file_name)} from #{tab.host}, but cancelled it. A close call."
      end
    end

    # What a trick was, and how to see one like it.
    def trick_explanation(trick)
      case trick.kind
      when "split_word"
        [ "“#{trick.text}” had invisible characters inside it, which can hide a word from filters.", "View raw shows them." ]
      when "lookalike_link"
        [ "“#{trick.text}” had letters from another alphabet that look the same. The link really goes to #{trick.real}.",
          "View raw shows a link's real address, and so does pointing at it in an email." ]
      when "reversed_name"
        [ "“#{trick.text}” was really a #{trick.real} file: a hidden character drew part of its name backwards.",
          "File details show a file's real ending." ]
      else
        [ "“#{trick.text}” was hidden #{HIDING_PLACES.fetch(trick.kind)}.", "View raw shows everything in a message." ]
      end
    end

    def check_cost(action)
      " (+#{action.penalty_seconds} s)" if action.penalty_seconds.positive?
    end

    def tab_label(tab)
      return "a page" unless tab
      tab.attachment ? shown_file_name(tab.file_name) : (tab.host || "a page")
    end

  # --- Signals missions ---------------------------------------------------------------

  def intercept_debrief_ending(attempt, scorecard)
    time = debrief_duration(scorecard.elapsed_seconds)
    case attempt.status
    when "completed" then "Every intercept solved or closed, in #{time}."
    when "stood_down" then "You stood down after #{time}. Any flag you hadn't found scores nothing."
    else "This mission was left open too long and closed. Any flag you hadn't found scores nothing."
    end
  end

  def intercept_debrief_headline(scorecard)
    return "A perfect mission: every flag found first time, with no hints." if scorecard.perfect?

    wrong = scorecard.intercepts.sum(&:wrong_answers)
    parts = [ "found #{scorecard.flags_found} of #{pluralize(scorecard.intercepts.size, "flag")}" ]
    parts << "made #{pluralize(wrong, "wrong guess")}" if wrong.positive?
    parts << "took #{pluralize(scorecard.hints.size, "hint")}" if scorecard.hints.any?
    "You #{parts.to_sentence}."
  end

  # [seconds into the mission, description, tone] for each move in a signals mission.
  def intercept_timeline(actions, scorecard)
    titles = scorecard.intercepts.to_h { |result| [ result.intercept.key, result.intercept.title ] }
    actions.map do |action|
      description, tone =
        case action.kind
        when "submit_flag"
          correct = action.result["correct"]
          [ "Submitted “#{action.result["answer"]}” for #{titles.fetch(action.target_key, "an intercept")}: #{correct ? "the flag" : "not it"}",
            correct ? :good : :warn ]
        when "use_hint" then [ "Took a hint", :warn ]
        when "stand_down" then [ "Stood down", :neutral ]
        else [ action.kind.humanize, :neutral ]
        end
      [ action.at_seconds, description, tone ]
    end
  end

  # The Workbench steps that decode an intercept, as a sentence: "From Base64, then ROT (shift letters): 13".
  def intercept_steps(intercept)
    intercept.undo_steps.map { |name, argument| Intercept::Workbench.describe(name, argument) }.join(", then ")
  end
end
