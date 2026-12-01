# The AI assistant: a made-up one, whose summaries are authored. It never calls a real model. In a
# mission that has it, it has a summary of every message, so being able to ask hints at nothing.
#
# Some summaries suggest what to do, on genuine messages and phishes alike. A phish can hijack its
# summary with hidden instructions (prompt injection). "Show what I read" gives all the text the
# assistant was given, hidden text included, which is how to catch that.
#
# Both moves are free. Each stores a copy of what it showed, so re-importing content can't change it.
module MissionAttempt::Assisted
  extend ActiveSupport::Concern

  def ask_assistant(message)
    acting_on(message) do
      reject "There's no assistant on this mission." unless mission.assistant?
      reject "The assistant has already summarised that." if assistant_answer(message)

      record :ask_assistant, message:, result: { "summary" => message.summary, "suggestion" => message.suggestion }.compact
    end
  end

  def show_assistant_input(message)
    acting_on(message) do
      reject "Ask the assistant first." unless assistant_answer(message)
      reject "You can already see what the assistant read." if assistant_input(message)

      record :show_assistant_input, message:, result: { "paragraphs" => message.paragraphs.values.map(&:text) }
    end
  end

  # { "summary" => …, "suggestion" => … }, if the player has asked.
  def assistant_answer(message)
    result_of(:ask_assistant, message)
  end

  # The paragraphs of text the assistant read, if the player has asked to see them.
  def assistant_input(message)
    result_of(:show_assistant_input, message)&.fetch("paragraphs")
  end

  private
    def result_of(kind, message)
      actions.find { |action| action.kind == kind.to_s && action.target_key == message.key }&.result
    end
end
