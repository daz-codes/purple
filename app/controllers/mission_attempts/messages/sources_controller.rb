# Opening and closing a message's source (View raw).
class MissionAttempts::Messages::SourcesController < ApplicationController
  include MissionPlay
  include MissionAttemptMessageScoped

  def create
    play { @attempt.view_raw(@message) }
  end

  def destroy
    play { @attempt.close_raw(@message) }
  end
end
