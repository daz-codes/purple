# Calls someone from the staff directory about a message.
class MissionAttempts::Messages::VerificationsController < ApplicationController
  include MissionPlay
  include MissionAttemptMessageScoped

  def create
    play { @attempt.verify_sender(@message) }
  end
end
