# Asks the assistant to summarise a message.
class MissionAttempts::Messages::SummariesController < ApplicationController
  include MissionPlay
  include MissionAttemptMessageScoped

  def create
    play { @attempt.ask_assistant(@message) }
  end
end
