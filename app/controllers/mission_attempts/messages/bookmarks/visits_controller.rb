# Opens a bookmarked site, by its neutral id, to check a message.
class MissionAttempts::Messages::Bookmarks::VisitsController < ApplicationController
  include MissionPlay
  include MissionAttemptMessageScoped

  def create
    play { @attempt.open_bookmark(@message, params[:bookmark_key]) }
  end
end
