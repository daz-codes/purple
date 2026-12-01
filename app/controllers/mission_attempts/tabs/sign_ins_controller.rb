# Pressing "Sign in" on a sign-in page, genuine or not. There's nowhere to type: the server only learns
# which chips were picked for the page's fields, the password included. The page carries on to a plain confirmation:
# whether that was a mistake waits for the debrief.
class MissionAttempts::Tabs::SignInsController < ApplicationController
  include MissionPlay

  def create
    play { @attempt.submit_credentials(details: Array(params[:details])) }
  end
end
