# Internal authoring rules, run within MissionImport's transaction and shared import context.
class Content::MissionImport
  module Summaries
    private
      # The rules that keep the AI assistant fair:
      # - it can summarise every message in a mission or none, so being able to ask says nothing;
      # - a genuine message that needs something always has a suggestion, so being told what to do says
      #   nothing either;
      # - a phish that hijacks its summary hides the instructions in its text, and the summary suggests
      #   something. LazyPlay also checks that judging messages by their suggestions never pays.
      def check_summaries
        summarised, silent = @messages.partition { |message| message.summary.present? }
        if summarised.any? && silent.any?
          message_node(silent.first).error!("needs a summary: the assistant can summarise every message in a mission, or none")
        end

        @messages.each do |message|
          node = message_node(message)
          if summarised.any? && message.legit? && !message.expects_archive? && message.suggestion.blank?
            node.error!("needs a suggestion: genuine messages that need something have one, so a suggestion never gives a phish away")
          end
          next unless message.hijacks_summary?

          node.error!("prompt_injection needs instructions hidden in the message's text") if message.tricks.none?(&:hidden_text?)
          node.error!("prompt_injection needs a summary and a suggestion, as hijacked by the hidden instructions") if message.suggestion.blank?
        end
      end
  end
end
