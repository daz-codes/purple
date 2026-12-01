# Shows everything the assistant read to summarise a message.
class MissionAttempts::Messages::AssistantInputsController < ApplicationController
  include MissionPlay
  include MissionAttemptMessageScoped

  def create
    play { @attempt.show_assistant_input(@message) }
  end
end
