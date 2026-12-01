# Uses the contact details in the message itself.
class MissionAttempts::Messages::CallBacksController < ApplicationController
  include MissionPlay
  include MissionAttemptMessageScoped

  def create
    play { @attempt.call_back(@message) }
  end
end
